#!/usr/bin/env bash
# Print the numeric release from a one-line route-klt.version file.
set -u
export LC_ALL=C

[[ -f $1 && ! -L $1 ]] || exit 2
release=
# Read to EOF so extra blank lines stay visible. A NUL delimiter is invalid.
if IFS= read -r -d '' release 2>/dev/null < "$1"; then
  exit 2
fi
release=${release%$'\n'}
[[ $release =~ ^[0-9]+(\.[0-9]+)*$ ]] || exit 2
printf '%s\n' "$release"
