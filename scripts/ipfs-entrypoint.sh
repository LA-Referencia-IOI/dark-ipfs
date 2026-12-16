#!/bin/sh
set -eu

export IPFS_PATH="${IPFS_PATH:-/data/ipfs}"
export LIBP2P_FORCE_PNET=1
NODE_NAME="${NODE_NAME:-storage-node}"
BOOTSTRAP_ENDPOINTS="${IPFS_BOOTSTRAP_ENDPOINTS:-${IPFS_BOOTSTRAP_API_MULTIADDRESSES:-${IPFS_BOOTSTRAP_MULTIADDRESSES:-}}}"
BOOTSTRAP_P2P_PORT="${IPFS_BOOTSTRAP_P2P_PORT:-4001}"
NEW_REPOSITORY=0

log() {
  printf '[%s] %s\n' "${NODE_NAME}" "$1"
}

# dark-ipfs: datastore-selector-v1
# The deployer selects a profile only for a new repository. Older bundles
# may already have initialized Pebble before calling us without arguments.
case "${1:-}" in
  ""|--datastore=flatfs) datastore=flatfs ;;
  --datastore=pebbleds) datastore=pebbleds ;;
  *) log "unsupported Kubo datastore argument"; exit 1 ;;
esac

if [ -n "${IPFS_SWARM_KEY_FILE:-}" ] && [ ! -r "${IPFS_SWARM_KEY_FILE}" ]; then
  log "swarm key is not readable: ${IPFS_SWARM_KEY_FILE}"
  exit 1
fi

if [ ! -f "${IPFS_PATH}/config" ]; then
  # A missing config in a nonempty directory may indicate a damaged identity.
  # Check before copying the swarm key, which would itself populate the repo.
  contents="$(ls -A "${IPFS_PATH}")"
  if [ -n "${contents}" ]; then
    log "refusing to initialize a nonempty Kubo repository without config"
    exit 1
  fi
  log "initializing persistent Kubo identity (${datastore})"
  if [ "${datastore}" = pebbleds ]; then
    ipfs init --empty-repo --profile=pebbleds,server >/dev/null
  else
    ipfs init --profile=server >/dev/null
  fi
  NEW_REPOSITORY=1
fi

# Never change a repository's backend on restart. The deployer also checks
# the complete mount layout during admission.
if [ -n "${1:-}" ]; then
  actual="$(ipfs config Datastore.Spec.type)"
  case "${datastore}:${actual}" in
    flatfs:mount|pebbleds:pebbleds) ;;
    *) log "Kubo datastore does not match the requested backend"; exit 1 ;;
  esac
fi

if [ -n "${IPFS_SWARM_KEY_FILE:-}" ]; then
  cp "${IPFS_SWARM_KEY_FILE}" "${IPFS_PATH}/swarm.key"
  chmod 600 "${IPFS_PATH}/swarm.key"
fi

# Private swarms must not inherit public-mainnet discovery endpoints. Kubo
# v0.41+ refuses to start with its default AutoConf URL when swarm.key is
# present. Configure those settings explicitly because the autoconf-off
# profile also clears the repository's saved bootstrap peers.
ipfs config --json AutoConf.Enabled false
ipfs config --json DNS.Resolvers null
ipfs config --json Routing.DelegatedRouters null
ipfs config --json Ipns.DelegatedPublishers null
ipfs config Routing.Type dht
ipfs config --json AutoTLS.Enabled false
ipfs config --json Swarm.Transports.Network.Websocket false
ipfs config Addresses.API /ip4/0.0.0.0/tcp/5001
ipfs config Addresses.Gateway /ip4/127.0.0.1/tcp/8080
if [ -n "${IPFS_ANNOUNCE_MULTIADDRESSES:-}" ]; then
  # The renderer provides a JSON array so a node can announce both its site
  # LAN and its inter-site VPN address.  Kubo validates multiaddrs itself.
  ipfs config --json Addresses.AppendAnnounce "${IPFS_ANNOUNCE_MULTIADDRESSES}"
elif [ -n "${IPFS_ANNOUNCE_MULTIADDRESS:-}" ]; then
  # Compatibility with bundles rendered before the multisite contract.
  ipfs config --json Addresses.AppendAnnounce "[\"${IPFS_ANNOUNCE_MULTIADDRESS}\"]"
else
  # An empty string is not a valid multiaddr and makes Kubo fail during node
  # construction. Keep the list empty for environments that do not announce.
  ipfs config --json Addresses.AppendAnnounce "[]"
fi
ipfs config --json Swarm.AddrFilters "[]"
# Existing private repositories retain known peers across an outage or remap.
# Clear public defaults only when initializing a new repository.
if [ "${NEW_REPOSITORY}" -eq 1 ]; then
  ipfs bootstrap rm --all >/dev/null || true
fi

resolve_bootstraps() {
  found=0
  for endpoint in ${BOOTSTRAP_ENDPOINTS}; do
    api_address="${endpoint%@*}"
    endpoint_port="${endpoint##*@}"
    [ "${endpoint_port}" = "${endpoint}" ] && endpoint_port="${BOOTSTRAP_P2P_PORT}"
    case "${api_address}" in
      /ip4/*/tcp/*)
        host_address="$(printf '%s\n' "${api_address}" | sed -n 's#^/ip4/\([^/]*\)/tcp/.*#\1#p')"
        peer_id="$(ipfs --timeout=3s --api "${api_address}" id -f='<id>' 2>/dev/null || true)"
        if [ -n "${host_address}" ] && [ -n "${peer_id}" ]; then
          address="/ip4/${host_address}/tcp/${endpoint_port}/p2p/${peer_id}"
          if ipfs bootstrap add "${address}" >/dev/null; then
            log "configured bootstrap ${address}"
            found=1
          fi
        fi
        ;;
      *)
        addresses="$(ipfs --timeout=3s --api "${api_address}" id -f='<addrs>' 2>/dev/null || true)"
        for address in ${addresses}; do
          if ipfs bootstrap add "${address}" >/dev/null; then
            log "configured bootstrap ${address}"
            found=1
          fi
        done
        ;;
    esac
  done
  return "$((1 - found))"
}

if [ "${NEW_REPOSITORY}" -eq 1 ] && [ -n "${BOOTSTRAP_ENDPOINTS}" ]; then
  log "waiting for an existing Kubo peer over the VPN"
  if [ "${CLUSTER_SEED:-false}" = "true" ]; then
    attempts=0
    until resolve_bootstraps || [ "${attempts}" -ge 5 ]; do
      attempts=$((attempts + 1))
      sleep 2
    done
    if [ -z "$(ipfs bootstrap list 2>/dev/null || true)" ]; then
      log "no existing peer found; seeding a new private swarm"
    fi
  else
    until resolve_bootstraps; do
      sleep 2
    done
  fi
elif [ "${NEW_REPOSITORY}" -eq 0 ]; then
  # An initialized or restored repository may lack the bootstrap routes
  # declared in its current deployment. Add reachable routes without clearing
  # saved ones or waiting for unavailable peers.
  if [ -n "${BOOTSTRAP_ENDPOINTS}" ]; then
    resolve_bootstraps || log "configured peers unavailable; keeping stored peer routes"
  fi
  log "starting the persistent private repository with its stored peer routes"
fi

exec ipfs daemon --migrate=true --agent-version-suffix=dark-ipfs
