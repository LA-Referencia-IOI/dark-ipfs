# dark-ipfs configuration

The deployer renders one environment per service from the operator inventory
(`storage.peers`, `storage.replication`, `infrastructure.ipfs/cluster`,
`overrides.settings.ipfs`). The variables below are what the entrypoints read.
Images: `ipfs/kubo` (digest-pinned in the deployer catalog) and
`ipfs/ipfs-cluster:v1.1.6`.

## Kubo (`ipfs-entrypoint.sh`)

The deployer maps `storage.peers.<peer>.datastore` to an entrypoint argument.
An omitted value or `flatfs` keeps the original invocation without arguments.
`pebbleds` passes `--datastore=pebbleds` for full Pebble. The script also
accepts explicit `--datastore=flatfs`. The `# dark-ipfs: datastore-selector-v1`
line declares support to the deployer during source preparation.

A nonempty directory without a config, an unsupported selector or a conflicting
explicit profile stops startup. Inspect the repository and inventory before
continuing. Changing the selector cannot migrate a repository. Use a reviewed
deployer replacement for a new identity on an empty destination.

| Variable | Default | Meaning |
|---|---|---|
| `NODE_NAME` | `storage-node` | Log prefix / logical peer name |
| `IPFS_PATH` | `/data/ipfs` | Repository |
| `IPFS_SWARM_KEY_FILE` | *(unset)* | Swarm key to copy into the repository (`/run/secrets/ipfs-swarm-key`) |
| `IPFS_BOOTSTRAP_ENDPOINTS` | *(empty)* | Space-separated Kubo API multiaddrs (`/ip4/H/tcp/5001`, optionally `@port`); fallbacks `IPFS_BOOTSTRAP_API_MULTIADDRESSES`, `IPFS_BOOTSTRAP_MULTIADDRESSES` |
| `IPFS_BOOTSTRAP_P2P_PORT` | `4001` | Swarm port used to build bootstrap addresses |
| `IPFS_ANNOUNCE_MULTIADDRESSES` | *(empty)* | JSON array of announce multiaddrs (LAN and/or VPN) |
| `IPFS_ANNOUNCE_MULTIADDRESS` | *(empty)* | Legacy single announce address |
| `CLUSTER_SEED` | `false` | `true` on the first peer: seeds a new swarm if no peer answers |
| `GOLOG_LOG_LEVEL` | image default | Daemon log level (inventory `overrides.settings.ipfs.logging.level`: `DEBUG`→`debug`, `INFO`, `WARNING`→`warn`, `ERROR`, `CRITICAL`→`error`) |
| `IPFS_TELEMETRY` | `off` | Set by the deployer |

## IPFS Cluster (`cluster-entrypoint.sh`)

| Variable | Default | Meaning |
|---|---|---|
| `CLUSTER_PEERNAME` | `storage-node` | Peer name and log prefix |
| `CLUSTER_PATH` | `/data/ipfs-cluster` | Cluster home (`IPFS_CLUSTER_PATH`) |
| `CLUSTER_SECRET_FILE` | *(required)* | File with the 64-hex shared secret (`/run/secrets/ipfs-cluster-secret`) |
| `IPFS_DARK_NET_ALIAS` | `ipfs` | Docker alias of the paired Kubo (`/dns4/<alias>/tcp/5001`); the deployer sets the Kubo service ID |
| `CLUSTER_PINTRACKER_CONCURRENTPINS` | `10` | `concurrent_pins` written into `service.json` on every start |
| `CLUSTER_BOOTSTRAP_ENDPOINTS` | *(empty)* | Space-separated Cluster REST multiaddrs (`/ip4/H/tcp/9094`, optionally `@port`); fallbacks `CLUSTER_BOOTSTRAP_API_MULTIADDRESSES`, `CLUSTER_BOOTSTRAP_MULTIADDRESSES` |
| `CLUSTER_BOOTSTRAP_P2P_PORT` | `9096` | Cluster swarm port for bootstrap addresses |
| `CLUSTER_ANNOUNCE_MULTIADDRESSES` | *(empty)* | JSON array of announce multiaddrs; legacy `CLUSTER_ANNOUNCE_MULTIADDRESS` |
| `CLUSTER_SEED` | `false` | `true` on the first Cluster peer |
| `CLUSTER_CRDT_CLUSTERNAME` | image default | Cluster name (consumed by the Cluster image's own environment handling) |
| `GOLOG_LOG_LEVEL` | image default | As for Kubo |

`.env.example` shows an older single-file layout (`NODE_ID`, `SITE_ID`,
`VPN_ADDRESS`, `IPFS_BOOTSTRAP_HOSTS`, `CLUSTER_REPLICATION_MIN/MAX`, image tags).
The deployer-rendered environment uses the names in the tables above; replication
factors are applied by Store API per request, not by these entrypoints. No secrets
belong in this repository.

## Ports

| Port | Service | Purpose | Exposure |
|---:|---|---|---|
| `4001/tcp+udp` | Kubo | Swarm | Private network between storage hosts |
| `5001/tcp` | Kubo | API | Private consumers only (Store API, Cluster) |
| `9096/tcp+udp` | Cluster | Cluster swarm | Private network between storage hosts |
| `9094/tcp` | Cluster | REST API | Private consumers/operators only |
| `9095/tcp` | Cluster | IPFS proxy | Private operators only |

The deployer derives published ports and networks from `infrastructure.ipfs`
(`swarm_port` 4001, `api_port` 5001) and `infrastructure.cluster` (`api_port`
9094, `p2p_port` 9096). Never expose the API ports publicly.
