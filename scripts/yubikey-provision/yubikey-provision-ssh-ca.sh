#!/usr/bin/env bash
set -euo pipefail

die() {
  printf '%s\n' "$*" >&2
  exit 1
}

require_empty_signing_slot() {
  local slot_info
  if slot_info=$("${piv[@]}" keys info 9c 2>&1); then
    die "Slot 9C already contains a private key on YubiKey $serial."
  fi
  [[ $slot_info == *'No key stored in slot 9C (SIGNATURE).' ]] || die "$slot_info"

  if slot_info=$("${piv[@]}" certificates export 9c - 2>&1); then
    die "Slot 9C already contains a certificate on YubiKey $serial."
  fi
  [[ $slot_info == *'No certificate found.' ]] || die "$slot_info"
}

(( $# <= 1 )) || die "Usage: ${0##*/} [serial]"
[[ -t 0 ]] || die 'Run this script in a terminal to enter the PIV PIN and PUK.'
if ! command -v ykman >/dev/null || ! command -v ssh-keygen >/dev/null; then
  die 'Enter the yubikey-provision shell first.'
fi

serial=${1-$(ykman list --serials)}
[[ $serial =~ ^[0-9]+$ ]] || die "Connect one YubiKey or pass its numeric serial to ${0##*/}."
ykman_device=(ykman --device "$serial")
piv=("${ykman_device[@]}" piv)
require_empty_signing_slot

piv_info=$("${piv[@]}" info)
if [[ ! $piv_info =~ ^PIV\ version:[[:blank:]]+([0-9]+)\.([0-9]+)\. ]] ||
   (( BASH_REMATCH[1] < 5 || (BASH_REMATCH[1] == 5 && BASH_REMATCH[2] < 4) )); then
  die 'An AES-256 PIV management key requires YubiKey firmware 5.4 or newer.'
fi
key_algorithm=ECCP384
if (( BASH_REMATCH[1] > 5 || BASH_REMATCH[2] >= 7 )); then
  key_algorithm=ED25519
fi

device_info=$("${ykman_device[@]}" info)
form_factor=$(sed -n 's/^Form factor:[[:blank:]]*//p' <<< "$device_info")
if [[ ! $form_factor =~ USB-([AC])([^[:alnum:]]|$) ]]; then
  die "Cannot identify the USB-A or USB-C form factor of YubiKey $serial."
fi
label="YK5${BASH_REMATCH[1]}"
subject="CN=SSH CA $label-$serial"
prefix="${label,,}-$serial"
keys_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../keys" && pwd -P)
artifacts=(ca.pub ca.crt ssh-signing-key.pub)
for artifact in "${artifacts[@]}"; do
  destination="$keys_dir/$prefix-$artifact"
  [[ ! -e $destination && ! -L $destination ]] || die "Already exists: $destination"
done

work=$(mktemp -d "$keys_dir/.ssh-ca-$serial.XXXXXX")
cleanup() {
  local status=$? artifact
  if (( status != 0 )); then
    for artifact in "${artifacts[@]}"; do
      if [[ -s $work/$artifact ]]; then
        printf 'Provisioning stopped. Staged public files are in %s.\n' "$work" >&2
        return
      fi
    done
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT

current_pin_args=()
current_puk_args=()
current_management_key_args=()
if grep -Fxq 'WARNING: Using default PIN!' <<< "$piv_info"; then
  current_pin_args=(--pin 123456)
fi
if grep -Fxq 'WARNING: Using default PUK!' <<< "$piv_info"; then
  current_puk_args=(--puk 12345678)
fi
if grep -Fxq 'WARNING: Using default Management key!' <<< "$piv_info"; then
  current_management_key_args=(--management-key 010203040506070801020304050607080102030405060708)
fi

printf 'Creating %s with %s. Set the PIV PIN and PUK when prompted.\n' "$subject" "$key_algorithm"
"${piv[@]}" access change-pin "${current_pin_args[@]}"
"${piv[@]}" access change-puk "${current_puk_args[@]}"
"${piv[@]}" access change-management-key --algorithm AES256 --generate --protect "${current_management_key_args[@]}"
require_empty_signing_slot

"${piv[@]}" keys generate --algorithm "$key_algorithm" --pin-policy ALWAYS --touch-policy ALWAYS 9c "$work/ca.pub"
"${piv[@]}" certificates generate --subject "$subject" --hash-algorithm SHA512 --valid-days 3650 9c "$work/ca.pub"
"${piv[@]}" certificates export 9c "$work/ca.crt"

slot_key=$("${piv[@]}" keys export 9c -)
[[ $slot_key == "$(<"$work/ca.pub")" ]] || die "Slot 9C on YubiKey $serial returned a different CA public key."
# ssh-keygen -i -m PKCS8 rejects Ed25519 public keys (OpenSSH #3195, #3838).
# https://bugzilla.mindrot.org/show_bug.cgi?id=3838
ssh_key=$("${ykman_device[@]}" script --force - "$work/ca.pub" <<'PY'
import sys
from pathlib import Path

from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat, load_pem_public_key

key = load_pem_public_key(Path(sys.argv[1]).read_bytes())
print(key.public_bytes(Encoding.OpenSSH, PublicFormat.OpenSSH).decode("ascii"))
PY
)
printf '%s Public key for Digital Signature\n' "$ssh_key" > "$work/ssh-signing-key.pub"

for artifact in "${artifacts[@]}"; do
  destination="$keys_dir/$prefix-$artifact"
  chmod 0644 "$work/$artifact"
  mv -T --update=none-fail -- "$work/$artifact" "$destination"
  printf 'Wrote %s\n' "$destination"
done
ssh-keygen -lf "$keys_dir/$prefix-ssh-signing-key.pub"
