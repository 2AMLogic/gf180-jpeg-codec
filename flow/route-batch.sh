#!/usr/bin/env bash
# Use the same client and PDK for submission, status and collection.
set -eu
. "$(dirname "$0")/pdk.env"

exec uvx --from klayout-tools==0.10.13 klt place-and-route "$@" \
  --backend batch --pdk "$PDK"
