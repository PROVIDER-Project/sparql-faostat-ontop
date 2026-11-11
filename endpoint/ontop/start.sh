#!/bin/sh
set -eu
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
# Respect an explicitly supplied external mapping file.
if [ "${ONTOP_MAPPING_FILE:-}" = "/tmp/provider-faostat.r2rml.ttl" ]; then
    rendered=$(mktemp /tmp/provider-faostat.XXXXXX)
    trap 'rm -f "$rendered"' EXIT HUP INT TERM
    sh "$script_dir/expand.sh" < "$script_dir/faostat.r2rml.ttl.in" > "$rendered"
    mv "$rendered" "$ONTOP_MAPPING_FILE"
    trap - EXIT HUP INT TERM
fi
exec /opt/ontop/entrypoint.sh "$@"
