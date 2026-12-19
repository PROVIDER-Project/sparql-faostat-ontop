#!/bin/sh
# Run only in the disposable Maven helper container, as the host user.
set -eu
group=${1:?groupId required}
artifact=${2:?artifactId required}
version=${3:?version required}
type=${4:?artifact type required}
output=${5:?output filename required}
case "$group:$artifact:$version:$type:$output" in
    *[!A-Za-z0-9_.:-]*) echo 'Unexpected character in artifact coordinates/output name' >&2; exit 1 ;;
esac

# A locally rebuilt database can keep its release coordinates while its bytes change, and
# Maven treats a local-repository hit as final for releases: it never reconsults the mounted
# file repository. Compare the file repository's checksum sidecar with the cached copy's; on
# mismatch (or a cache entry without one) drop that version directory so dependency:copy
# fetches fresh bytes. Artifacts absent from /database-repository have no sidecar to compare,
# so remote-only releases - immutable by construction - never reach this branch.
if [ -d /database-repository ]; then
    gpath=$(printf '%s' "$group" | tr '.' '/')/"$artifact"/"$version"
    entry="$artifact-$version.$type"
    repo_sidecar="/database-repository/$gpath/$entry.sha1"
    cache_dir="/maven-cache/$gpath"
    if [ -f "$repo_sidecar" ]; then
        if [ "$(cat "$repo_sidecar" 2>/dev/null)" != "$(cat "$cache_dir/$entry.sha1" 2>/dev/null)" ]; then
            rm -rf "$cache_dir"
        fi
    fi
fi

mkdir -p /tmp/maven-home /tmp/resolved
set -- --batch-mode --no-transfer-progress --strict-checksums \
    --global-settings /opt/build/maven-settings.xml \
    -Dmaven.repo.local=/maven-cache
if [ -f /tmp/maven-home/.m2/settings.xml ]; then
    set -- "$@" --settings /tmp/maven-home/.m2/settings.xml
fi
if [ "${MAVEN_OFFLINE:-false}" = true ]; then
    set -- "$@" --offline
fi
mvn "$@" org.apache.maven.plugins:maven-dependency-plugin:3.11.0:copy \
    "-Dartifact=$group:$artifact:$version:$type" \
    -DoutputDirectory=/tmp/resolved -Dmdep.overWriteReleases=true
mv "/tmp/resolved/$artifact-$version.$type" "/artifacts/$output"
sha1sum "/artifacts/$output" | cut -d ' ' -f 1 > "/artifacts/$output.sha1"
chmod 0644 "/artifacts/$output" "/artifacts/$output.sha1"
touch -d @0 "/artifacts/$output" "/artifacts/$output.sha1"
