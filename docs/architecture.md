# dark-ipfs architecture

`dark-ipfs` supplies the **entrypoint scripts** that turn the stock `ipfs/kubo`
and `ipfs/ipfs-cluster` images into dARK storage peers. It has no application
code: containers, networks and configuration are rendered by the
[dark-deployer](https://github.com/LA-Referencia-IOI/dark-deployer) from the
operator inventory, which mounts these scripts read-only.

> This repository has no `docker-compose.yml`. The `Makefile` and
> `scripts/smoke-test.sh` expect a Compose file and `.env.node` in the repository
> root (a layout from earlier standalone use); with the current deployer they are
> only useful on a directory prepared that way.

## Storage pair

Each declared storage peer has a Kubo and a Cluster service; peers can be
placed on hosts according to the inventory. The pairs form **one global CRDT Cluster**
over the private (VPN/LAN) network.

```mermaid
flowchart LR
    subgraph H1["Host A (seed)"]
        K1["Kubo<br/>ipfs-entrypoint.sh"] --- C1["Cluster peer<br/>cluster-entrypoint.sh"]
    end
    subgraph H2["Host B"]
        K2["Kubo"] --- C2["Cluster peer"]
    end
    K1 <-->|"private swarm 4001<br/>swarm key"| K2
    C1 <-->|"Cluster swarm 9096<br/>shared secret, CRDT"| C2
    S["Store API"] -->|"Kubo API 5001"| K1
    S -->|"Cluster REST 9094"| C1
```

In the deployer's Compose project the Kubo and Cluster peers are **separate
services** (`ipfs-kubo`, `ipfs-cluster`), sorted by ID; the first of each kind
(`CLUSTER_SEED=true`) seeds a new swarm/Cluster and every other peer discovers a
running peer through its private API and joins.

Mounts per service:

| Service | Entrypoint | Data | Secret |
|---|---|---|---|
| Kubo | `.../dark-ipfs/scripts/ipfs-entrypoint.sh` → `/usr/local/bin/ipfs-entrypoint.sh` | `/data/ipfs` | `/run/secrets/ipfs-swarm-key` |
| Cluster | `.../dark-ipfs/scripts/cluster-entrypoint.sh` → `/usr/local/bin/cluster-entrypoint.sh` | `/data/ipfs-cluster` | `/run/secrets/ipfs-cluster-secret` |

Kubo also gets `IPFS_TELEMETRY=off`. Both persistent directories hold identities;
losing a volume destroys a peer identity and its local content.

## `ipfs-entrypoint.sh` (Kubo)

1. `IPFS_PATH` defaults to `/data/ipfs`. `LIBP2P_FORCE_PNET=1` forces the
   private network. Check that the supplied swarm key can be read.
2. Initialize only an empty directory without a config. The default runs
   `ipfs init --profile=server` (FlatFS and LevelDB). With
   `--datastore=pebbleds`, run `ipfs init --empty-repo --profile=pebbleds,server`.
   Both paths set `NEW_REPOSITORY=1` so a new non-seed waits for a peer.
   An existing config always skips initialization.
3. For an explicit selector, check the top-level datastore type before
   copying the swarm key (mode 600). Without a selector, preserve the
   existing layout, including Pebble initialized by an older deployer.
4. On **every** start, configure the private swarm explicitly. Set `AutoConf.Enabled=false`, no delegated routers/publishers/DNS
   resolvers, `Routing.Type=dht`, `AutoTLS` off, websocket transport off, API on
   `0.0.0.0:5001`, gateway on `127.0.0.1:8080`, announce addresses from
   `IPFS_ANNOUNCE_MULTIADDRESSES` (JSON array; legacy single
   `IPFS_ANNOUNCE_MULTIADDRESS` accepted), `Swarm.AddrFilters=[]`.
5. New repository only: `ipfs bootstrap rm --all` (drop public defaults).
6. New repository with `IPFS_BOOTSTRAP_ENDPOINTS` (Kubo API multiaddrs, optionally
   `addr@p2p-port`): resolve each peer ID through its API and add
   `/ip4/<host>/tcp/<port>/p2p/<id>` as bootstrap. The seed retries 5 times (2 s)
   and otherwise starts a new swarm; non-seeds retry until a peer answers.
7. Existing repository: try each configured Kubo API once with a three-second
   timeout per endpoint. Add resolved bootstrap routes and keep stored routes.
   Start the daemon even when every bootstrap peer is down.
8. `exec ipfs daemon --migrate=true --agent-version-suffix=dark-ipfs`.

## `cluster-entrypoint.sh` (IPFS Cluster)

1. `IPFS_CLUSTER_PATH` = `CLUSTER_PATH` (default `/data/ipfs-cluster`).
2. `CLUSTER_SECRET_FILE` must be readable and contain exactly 64 hexadecimal
   characters; it is exported as `CLUSTER_SECRET`.
3. No `service.json` → `ipfs-cluster-service init`, `NEW_REPOSITORY=1`.
4. On every start, patch the persistent `service.json`: `concurrent_pins` =
   `CLUSTER_PINTRACKER_CONCURRENTPINS` (default 10, numeric); Kubo
   `node_multiaddress` → `/dns4/<IPFS_DARK_NET_ALIAS>/tcp/5001`; loopback listeners
   `9094/9095/9096/9097` → `0.0.0.0`; `announce_multiaddress` from
   `CLUSTER_ANNOUNCE_MULTIADDRESSES` (JSON array) or the legacy single variable.
5. New repository with `CLUSTER_BOOTSTRAP_ENDPOINTS` (Cluster REST multiaddrs
   `/ip4/host/tcp/9094[@p2p-port]`): query `ipfs-cluster-ctl id`, build routable
   `/ip4/<host>/tcp/<p2p-port>/p2p/<peer-id>` addresses (remote APIs report
   Docker-private addresses, so the inventory host is kept) and
   `ipfs-cluster-service daemon --bootstrap <addresses>`; seed retries 5 times,
   others until success.
6. Otherwise `ipfs-cluster-service daemon` (first peer, or an existing repository
   with stored routes and CRDT state).

## Replication and pin flow

The Cluster replication factors come from the inventory (`storage.replication`:
`publish_after_replicas`, `target_replicas`). Store API adds content through
Cluster REST with `replication-min=1/max=1` and later raises the allocation; the
Minter publishes after both metadata CIDs reach `publish_after_replicas`
confirmed pins and waits for the target before purging payloads. See the
[Store API architecture](https://github.com/LA-Referencia-IOI/dark-store-api).

## Restart and recovery behavior

- Identity creation and the bootstrap wait happen **only for a new repository**; a
  surviving repository serves its blocks even if no peer is reachable.
- Peer routes are not rewritten when addresses change; reconcile them explicitly
  (in the deployer, `cluster rejoin` changes only a peer's persistent routes).
- There is no automated volume reset. Global audits, coverage and pin transfer are
  deployer operations (`pins` command group).
