# dark-ipfs operations

## Inspect a running pair (deployed by the deployer)

```bash
# From the operator machine
./deploy.sh service status --deployment ID
./deploy.sh logs --deployment ID --service SERVICE_ID
./deploy.sh verify --deployment ID
./deploy.sh pins coverage --deployment ID ...     # catalog coverage per Kubo
./deploy.sh pins verify --deployment ID ...       # local-block audit
./deploy.sh cluster rejoin --deployment ID --service CLUSTER_SERVICE_ID --operation OP
```

On a host, with the generated Compose project:

```bash
docker exec <kubo container> ipfs id
docker exec <cluster container> ipfs-cluster-ctl id
docker exec <cluster container> ipfs-cluster-ctl peers ls
docker exec <cluster container> ipfs-cluster-ctl status <cid>
```

## Makefile targets (standalone layout)

`Makefile` targets assume a `docker-compose.yml` and an `.env.node` (or
`ENV_FILE=...`) in the repository root, which this repository does not contain.
They apply only to a directory prepared that way.

| Target | Action |
|---|---|
| `validate` | `docker compose config --quiet`; fails if the env file is missing |
| `up` / `down` / `ps` / `logs` | Start, stop (volumes preserved), list, follow logs |
| `identity` | Print Kubo (`ipfs id`) and Cluster (`ipfs-cluster-ctl id`) identities |
| `smoke-test` | Run `scripts/smoke-test.sh` |
| `reset` | Always refuses; there is no automatic volume reset |

## Smoke test (`scripts/smoke-test.sh`)

Checks `ipfs id` and `ipfs-cluster-ctl id`, adds a unique payload with
`--cid-version=1 --pin=true` through the **Cluster proxy** (`/dns4/cluster/tcp/9095`),
polls `ipfs-cluster-ctl status` for up to 60 × 2 s until the CID is `pinned`, reads it
back with `ipfs cat` and compares. It exits non-zero on timeout or mismatch.

## Tests

```bash
python3 -m unittest discover -s tests -p 'test_*entrypoint_restart.py'
```

No Docker or network is needed. `test_ipfs_entrypoint_restart.py` and
`test_cluster_entrypoint_restart.py` check persistent startup with unavailable
bootstrap APIs, preservation of saved routes, and initial discovery for new seed
and non-seed repositories (the Cluster tests mock Linux-only commands).

## Troubleshooting

| Symptom | Likely cause | Action |
|---|---|---|
| Kubo exits: `swarm key is not readable` | Secret mount missing | Check `/run/secrets/ipfs-swarm-key` mount |
| Cluster exits: `Cluster secret must contain exactly 64 hexadecimal characters` | Wrong secret format | Check the mount and restore the existing shared secret from protected recovery material |
| New non-seed peer loops on `waiting for an existing ... peer` | Bootstrap API unreachable over the VPN | Check routes, ports 5001/9094, seed health |
| Peer restarted on a new address cannot find others | Stored routes are used on restart | Update routes explicitly (`cluster rejoin`) |
| Several Cluster peers report the same Kubo identity | A repository was cloned | Each pair needs its own volumes/identity |
| Content catalog present but blocks missing | Catalog ≠ local blocks | `pins coverage` and `pins verify` |
| Daemon logs too quiet | Production `warning` level | Set `overrides.settings.ipfs.logging.level` to `DEBUG` in the inventory and update |

## Safety

Never delete the Kubo or Cluster volumes without a backup and confirmation of the
exact node: they hold the peer identities and local content. Structural backups
capture identities but not blocks or the pin catalog; recovery relies on live Kubo
donors (see the deployer's backup and recovery chapter).
