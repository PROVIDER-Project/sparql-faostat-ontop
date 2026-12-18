# syntax=docker/dockerfile:1

# Artifacts are resolved by `make resolve` before Docker packaging.
ARG ENDPOINT_VERSION=0.0.5
ARG FAOSTAT_VERSION=0.0.2
ARG DUCKDB_JDBC_VERSION=2.0.1.0

FROM debian:bookworm-slim AS extraction-tools
RUN apt-get update \
    && apt-get install -y --no-install-recommends zstd \
    && rm -rf /var/lib/apt/lists/*
FROM extraction-tools AS database
COPY target/artifacts/faostat.duckdb.zst target/artifacts/faostat.duckdb.zst.sha1 /artifacts/
RUN zstd --decompress /artifacts/faostat.duckdb.zst -o /artifacts/faostat.duckdb \
    && test -s /artifacts/faostat.duckdb \
    && rm /artifacts/faostat.duckdb.zst \
    && chmod 0444 /artifacts/faostat.duckdb \
    && touch -d @0 /artifacts/faostat.duckdb

# Independent data/JDBC layers survive runtime base changes (Ontop UID/GID 999).
# This target can also be built/tagged for downstream FROM-based customization.
FROM ghcr.io/provider-project/provider-ontop:5.5.0-1 AS data-base
COPY --link --from=database --chown=999:999 /artifacts/faostat.duckdb /data/faostat.duckdb
COPY --link --from=database --chown=999:999 /artifacts/faostat.duckdb.zst.sha1 /opt/ontop/input/

FROM data-base AS endpoint-base
COPY --link --chown=999:999 target/artifacts/duckdb_jdbc.jar /opt/ontop/jdbc/duckdb_jdbc.jar
COPY --link --chown=999:999 target/artifacts/duckdb_jdbc.jar.sha1 /opt/ontop/input/

# Small endpoint-specific layers follow all shared data/runtime layers.
FROM endpoint-base AS endpoint
ARG ENDPOINT_VERSION

USER root
RUN apt-get update \
    && apt-get install -y --no-install-recommends gettext-base \
    && rm -rf /var/lib/apt/lists/*
USER ontop

COPY --chown=ontop:ontop LICENSE LICENSING.md /opt/ontop/licenses/
COPY --chown=ontop:ontop third-party/ /opt/ontop/licenses/third-party/

COPY --chown=ontop:ontop ontop/faostat.r2rml.ttl.in ontop/namespaces.sh ontop/expand.sh ontop/start.sh ontop/faostat.properties ontop/faostat-constraints.lst ontop/faostat-lenses.json /opt/ontop/input/
COPY --chown=ontop:ontop README.md ontop/faostat-geographic-definitions.meta.md /opt/ontop/input/

ENV ONTOP_MAPPING_FILE=/tmp/provider-faostat.r2rml.ttl \
    ONTOP_PROPERTIES_FILE=/opt/ontop/input/faostat.properties \
    ONTOP_CONSTRAINT_FILE=/opt/ontop/input/faostat-constraints.lst \
    ONTOP_LENSES_FILE=/opt/ontop/input/faostat-lenses.json \
    ONTOP_LOG_LEVEL=debug
# Expand namespace defaults/overrides, then delegate through provider-ontop's property configuration.
ENTRYPOINT ["/bin/sh", "/opt/ontop/input/start.sh"]

ARG FAOSTAT_VERSION
ARG DUCKDB_JDBC_VERSION
LABEL org.opencontainers.image.title="PROVIDER FAOSTAT SPARQL endpoint" \
      org.opencontainers.image.source="https://github.com/PROVIDER-Project/sparql-faostat-ontop" \
      org.opencontainers.image.description="Ontop endpoint with a preloaded FAOSTAT QCL 2025 database" \
      org.opencontainers.image.version="${ENDPOINT_VERSION}" \
      org.aksw.faostat.artifact.version="${FAOSTAT_VERSION}" \
      org.aksw.faostat.artifact.checksum.algorithm="SHA-1" \
      org.aksw.faostat.data.license="https://creativecommons.org/licenses/by/4.0/" \
      org.aksw.faostat.data.terms="https://www.fao.org/contact-us/terms/db-terms-of-use/en/" \
      org.aksw.faostat.jdbc.version="${DUCKDB_JDBC_VERSION}"
