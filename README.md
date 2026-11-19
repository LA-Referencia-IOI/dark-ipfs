# dark-ipfs storage node

New platform developer: follow [developer onboarding](https://github.com/LA-Referencia-IOI/dark-deployer/blob/main/docs/developer-onboarding.md)
for the complete local stack, signed requests and component iteration.

This repository runs exactly one production storage pair per server:

```text
Kubo + IPFS Cluster peer
```

The current deployer renders one Compose project per machine and one pair per
inventory storage peer. Multiple pairs join a global CRDT Cluster over the
declared LAN/VPN or Docker-lab networks. Store API is a separate component.

## Generated configuration

The operator-v3 inventory declares storage peers, routing and replication. The
deployer generates per-service env files, persistent paths and mounts for Kubo
and Cluster, including bootstrap routes, a shared swarm key and Cluster secret.
Persistent peer identities and private configuration remain outside Git.
There is no standalone `docker-compose.yml` or generated `.env.node` in a clean
component checkout. Older `developer`/Developer-HA `.env.node` instructions are
not the current installation workflow. Use the platform onboarding guide above
to install the local pair and inspect its managed services.

## Logging

The deployer passes `GOLOG_LOG_LEVEL` to both Kubo and IPFS Cluster. Production
uses `warning` by default; set `overrides.settings.ipfs.logging.level` to `DEBUG` in a
local or diagnostic inventory to include detailed daemon logs. The entrypoint's
startup messages remain intentionally concise.

The entrypoint applies Kubo's `autoconf-off` profile on every start and disables
anonymous telemetry. Private swarms use only their explicitly configured
bootstrap peers and do not inherit discovery, routing, publishing or AutoTLS
endpoints from the public IPFS mainnet.

Required VPN connectivity:

| Port | Purpose |
| ---: | --- |
| `4001/tcp+udp` | Kubo swarm |
| `9096/tcp+udp` | Cluster swarm |
| `5001/tcp` | Kubo API, private consumers only |
| `9094/tcp` | Cluster REST, private consumers/operators only |
| `9095/tcp` | Cluster Proxy, private operators only |

## Operations

From the `dark-deployer` root after installation:

```bash
./deploy.sh service status --deployment dark-operator-local
./deploy.sh logs --deployment dark-operator-local --service ipfs-storage-a --service cluster-storage-a
./deploy.sh verify --deployment dark-operator-local
```

The signed deposit notebooks in the onboarding guide check storage through Store
and retrieve content through Kubo. Global audits and transfers use deployer
`pins` commands; Cluster membership repair uses `cluster rejoin`.

The legacy Make targets and `scripts/smoke-test.sh` require a separately prepared
Compose layout, which this repository does not supply. They cannot bootstrap a
clean checkout. See [operations](docs/operations.md) for their limited scope.
There is no automatic volume reset: removing data destroys peer identities and
local content.

## Persistent repositories after a peer outage

Kubo and Cluster entrypoints initialize identities and wait for bootstrap APIs only for a new repository. On restart, an existing repository starts its daemon using stored peer routes and state, even when all configured bootstrap APIs are unavailable. Kubo preserves its existing bootstrap list instead of clearing it on every restart. This lets a surviving node serve recovery data independently.

Kubo also tries each configured bootstrap endpoint once at restart and adds reachable routes to its saved list. Reconcile obsolete routes explicitly when hosts change addresses. API management addresses and advertised P2P addresses may differ. Preserve identities, swarm/Cluster secrets and CRDT state while updating routes. Greenfield seed behavior remains supported.


Run the entrypoint regression tests without Docker or network access:

```sh
python3 -m unittest discover -s tests -p 'test_*entrypoint_restart.py'
```

These tests exercise persistent startup with unavailable bootstrap APIs, preservation of saved routes, and initial discovery for new seed and non-seed repositories. The Cluster tests mock Linux-only in-place configuration edits on macOS; they verify startup ordering rather than listener configuration. The restart behavior was also exercised with real Kubo and Cluster containers in the isolated AWS backup lab.

## Documentation

- [Architecture](docs/architecture.md): storage pair, entrypoint logic, restart behavior.
- [Configuration](docs/configuration.md): environment variables and ports.
- [Operations](docs/operations.md): inspection, Makefile, smoke test, tests, troubleshooting.
- Platform context: [dARK architecture](https://github.com/LA-Referencia-IOI/dark-deployer/blob/main/docs/architecture.md)
  in the dark-deployer repository.
