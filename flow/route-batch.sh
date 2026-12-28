#!/usr/bin/env bash
# Use the same client and PDK for submission, status and collection.
set -eu
here="$(dirname "$0")"

if ! pin=$(bash "$here/read-route-klt.sh" "$here/route-klt.version"); then
  echo "route-batch.sh: missing or invalid klt pin in $here/route-klt.version" >&2
  exit 2
fi

. "$here/pdk.env"

exec uvx --from "klayout-tools==$pin" klt place-and-route "$@" \
  --backend batch --pdk "$PDK"
