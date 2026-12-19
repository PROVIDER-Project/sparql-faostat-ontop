# FAOSTAT Ontop endpoint

Package the preloaded FAOSTAT database, JDBC driver and mappings into an Ontop
image. Startup requires no data download or ingestion.

## Build and run

Requires GNU Make and Docker with BuildKit/Compose. From this folder:

```sh
make build
make up
```

The database is resolved from `../database/target/m2` by default when present,
with a separate Maven cache and remote repositories available too. To populate
that project-local repository first:

```sh
mvn -f ../database/pom.xml -P local deploy
```

The `local` profile skips installation into your normal Maven repository,
keeping the generated dataset separate from other artifacts. Without it,
`mvn install` and `mvn deploy` also install the dataset into the configured
local repository (usually `~/.m2/repository`).

The service runs at [localhost:8081/sparql](http://localhost:8081/sparql).
`make up` builds before starting; `make down` stops it. Use `make help` for all
targets and `make show-config` to inspect settings.

## Configuration

Release defaults live in the tracked `build.conf`: plain `VAR=VAL` entries for
`VERSION`, `DATABASE_VERSION` and `DUCKDB_JDBC_VERSION`, also sourceable in Bash
with `. ./build.conf`. Edit this file when releasing a new version.

Override settings on Make's command line, through the environment, or in an
optional `.env` file (copy `.env.example`; use unquoted Make assignments).
Precedence: command line, `.env`, environment, then `build.conf` defaults.

```sh
make build DATABASE_REPOSITORY=/path/to/m2
make build VERSION=0.0.5 DATABASE_VERSION=0.0.2
```

| Variable | Default / purpose |
| --- | --- |
| `DATABASE_REPOSITORY` | `../database/target/m2`; set empty to disable |
| `M2_DIR` | `target/maven-cache`; contains the writable `repository/` cache |
| `M2_SETTINGS` | `~/.m2/settings.xml` |
| `M2_SECURITY` | `~/.m2/settings-security.xml` |
| `DATA_REPOSITORY_URL` | `https://maven.inf-ai.duckdns.org/releases` |
| `VERSION` / `DATABASE_VERSION` | Independent endpoint/database versions; `0.0.5` / `0.0.2` |
| `DUCKDB_JDBC_VERSION` | `2.0.1.0`; keep compatible with the database |
| `REPOSITORY` | `ghcr.io/provider-project/sparql-faostat-ontop` |
| `IMAGE` | `$(REPOSITORY):$(VERSION)` |
| `PORT` | `8081` |

The publication folder is read-only; `M2_DIR` is a separate writable cache.
To resolve a normal host Maven installation instead:

```sh
make build M2_DIR="$HOME/.m2" DATABASE_REPOSITORY=
```

Existing settings/security files are mounted read-only into the Maven helper.
Mirrors, profiles and credentials apply; cache/settings files stay out of image
layers. A broad `mirrorOf=*` needs an exclusion such as `*,!faostat-local-build`
to allow direct reads from the project-local publication repository.

Maven uses cached releases first, so publish changed data under a new version.
`MAVEN_OFFLINE=true` works after all artifacts and plugins have been cached;
even a file repository needs an initial normal resolution.

## Publish to GHCR

```sh
make login GHCR_USER=YOUR_GITHUB_USERNAME
make publish VERSION=0.0.5 DATABASE_VERSION=0.0.2
```

`publish` first checks the exact remote `IMAGE`. By default, an existing tag stops publication
with instructions to change `VERSION` in `build.conf` or pass `VERSION=...`.
Authentication/network errors also stop it; only an explicit missing manifest
allows building and pushing. This is best-effort: a concurrent publisher can
still create the tag between the check and push.

After building, `publish` also checks locally known manifest digests against the
destination repository, regardless of tag, and stops if one already exists.
It does not compare local image IDs with registry manifest digests. If Docker
has no local manifest digest, this best-effort check is skipped with a message.
This is exact-manifest detection, not a comparison of equivalent filesystem
contents; changed labels or build attestations can produce different digests.

For an intentional replacement, use `make publish FORCE=true`. This allows
existing tags and manifest digests, with a warning; build failures and registry
errors still stop publication. The default is `FORCE=false`.

`build` freely replaces the local image and performs neither registry check.
Authenticate with a GitHub token that can write packages and choose public package visibility if
anonymous pulls are needed. See [GitHub's registry documentation](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry).
Use new endpoint versions for mapping/configuration changes; the database
version can stay fixed.

## Design and storage

`make resolve` runs a disposable Maven container to copy the database and JDBC
artifacts into `target/artifacts`; `make build` resolves before Docker packaging.
The helper uses your UID/GID. It does not generate or publish the database.
Direct `docker build` requires an earlier `make resolve`.

The image expands the database into its first added runtime layer, followed by
JDBC, mappings and configuration. Ontop runs as a non-root user; DuckDB is
read-only and spill files use `/tmp/duckdb`. Allow about 859 MiB for the expanded
database, plus runtime and build cache.

Database and JDBC files use BuildKit's `COPY --link` with numeric ownership
(`999:999`, Ontop's user/group), so updating the runtime base can reuse those
layers. File timestamps are normalized during resolution/extraction. An initial
migration can still upload new layers; subsequent pushes to the same repository
reuse matching blobs already present there.

Maven downloads live in `target/maven-cache/repository`; staged files live in
`target/artifacts`. Docker manages image layers and its build cache separately.
Cleaning the database project removes its publication folder, but leaves the
endpoint cache intact; resolution compares checksums against it, so an artifact
rebuilt under unchanged coordinates is detected and re-resolved instead of
silently reused. Avoid concurrent builds sharing an output folder.

For Kubernetes, use the sibling [Ontop Helm chart](../../helm-charts/charts/ontop/README.md)
and select the published image tag or digest.

## Runtime properties and timeouts

The base image is `ghcr.io/provider-project/provider-ontop:5.5.0-1` (Ontop 5.5.0).
It supplies a default query timeout of 120 seconds. Override or add Java
properties at container startup, for example with Compose:

```yaml
environment:
  ONTOP_PROPERTIES: |
    ontop.query.defaultTimeout=60
    jdbc.property.memory_limit=1GB
```

`ONTOP_PROPERTIES` overrides the bundled properties without changing the file;
namespace expansion still runs first. A missing explicitly selected properties
file fails startup. Set the timeout to `0` to disable it. This JDBC timeout covers
SQL execution, not a hard deadline for subsequent result streaming. Engine
parallelism remains unchanged.

## Streaming query results

`jdbc.property.jdbc_stream_results=true` enables DuckDB JDBC's opt-in streaming
mode. Otherwise the driver materializes the complete SQL result before returning
rows. Client-side `.stream().limit(10)` only limits consumption; use SPARQL
`LIMIT 10` when the server should return at most ten rows.

Streaming does not change the engine thread count: scans and aggregations can
still run in parallel. Blocking SQL operators such as sorting and duplicate
elimination can still consume memory before returning rows. Slow consumers keep a connection occupied, and errors can arrive after
part of a response has been sent. Strict RDF semantics remain enabled. Budget
DuckDB native memory alongside the JVM heap and provision scratch space for queries that need it.
See [DuckDB result handling](https://duckdb.org/docs/current/clients/java/result_handling).

## Tests

`make check` runs orchestration and available JDBC streaming checks without
Docker. `make test` also builds the image and checks SPARQL results, types, country links and runtime permissions
in an isolated container. Python 3 is required.

The JDBC streaming regression check uses a JDK and the resolved driver (or
`DUCKDB_JDBC_JAR`), without Docker:

```sh
python3 -m unittest discover -s tests -p test_jdbc_streaming.py -v
```

## Sources and licence

See the [source attribution and licence](../README.md#sources-and-licence).
Attribution and geographic provenance are also included in the image.

Project material is [Apache-2.0 licensed](LICENSE). See [licensing notes](LICENSING.md)
for third-party/data terms and the AI-assisted provenance of that information.
The image includes these files under `/opt/ontop/licenses/`.

## Namespace expansion

`ontop/faostat.r2rml.ttl.in` is the mapping source. Each endpoint has its own
`ontop/namespaces.sh`, which supplies defaults while preserving nonempty environment
overrides. `ontop/expand.sh` substitutes only `NS_GLOBAL_O`, `NS_GLOBAL_R`, `NS_FAOSTAT_O`, `NS_FAOSTAT_R`;
unrelated dollar expressions remain literal. It requires `envsubst` (gettext).

Render manually from this directory:

```sh
sh ontop/expand.sh < ontop/faostat.r2rml.ttl.in > /tmp/faostat.r2rml.ttl
```

The container renders to `/tmp/provider-faostat.r2rml.ttl` on startup, then runs
provider-ontop's entrypoint as the unprivileged `ontop` user. Pass namespace
overrides with `docker run -e NS_FAOSTAT_R=https://staging.example.org/faostat/ ...`
or add them to your Compose/Kubernetes container environment. Host environment
variables must be explicitly forwarded to a container. An explicit
`ONTOP_MAPPING_FILE` pointing elsewhere bypasses the bundled mapping expansion.

Defaults use `schema.projekt-provider.de/global#` for shared terms (including
`hasCountry`), `schema.projekt-provider.de/faostat#` for project terms, and
`data.projekt-provider.de/` for instance IRIs. Release/snapshot paths retain their
existing values. No database reload or reindex is required.
