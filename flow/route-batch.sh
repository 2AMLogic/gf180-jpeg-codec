#!/usr/bin/env bash
# Use the same client and PDK for submission, status and collection.
set -eu
here="$(dirname "$0")"

pin=$(cat "$here/route-klt.version" 2>/dev/null || true)
if [[ ! $pin =~ ^[0-9][0-9A-Za-z.]*$ ]]; then
  echo "route-batch.sh: missing or invalid klt pin in $here/route-klt.version" >&2
  exit 2
fi

. "$here/pdk.env"

exec uvx --from "klayout-tools==$pin" klt place-and-route "$@" \
  --backend batch --pdk "$PDK"
