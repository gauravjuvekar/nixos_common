#!/usr/bin/env bash

if (( $# > 1 )); then
  printf 'Usage: %s [serial]\n' "${0##*/}" >&2
  exit 1
fi
serial=${1-$(ykman list --serials)} || exit
if [[ ! $serial =~ ^[0-9]+$ ]]; then
  printf 'Connect one YubiKey or pass its numeric serial to %s.\n' "${0##*/}" >&2
  exit 1
fi

ykman_device=(ykman --device "$serial")
info=$("${ykman_device[@]}" info) || exit
echo "$info"

"${ykman_device[@]}" config usb --enable u2f --enable fido2 --enable oath --enable piv --enable openpgp
"${ykman_device[@]}" config usb --disable otp --disable hsmauth

if [[ "$info" =~ NFC ]]
then
  "${ykman_device[@]}" config nfc --enable u2f --enable fido2 --enable oath --enable openpgp
  "${ykman_device[@]}" config nfc --disable otp --disable piv --disable hsmauth
fi

echo "Set FIDO PIN"
"${ykman_device[@]}" fido access change-pin

echo "Set OATH PIN"
"${ykman_device[@]}" oath access change
