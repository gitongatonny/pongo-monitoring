#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
session="$HOME/.pongo-assessment/live-session"
local_url=http://127.0.0.1:18114
open_browser=false
reconnect=false
if [[ "${1:-}" == --reconnect ]]; then reconnect=true; shift; fi
case "${1:-}" in
  '') ;;
  --open) open_browser=true ;;
  *) echo "Usage: $0 [--reconnect] [--open]" >&2; exit 2 ;;
esac

public_url=
cf_ip=
verify_public_link() {
  local attempt deadline public_version local_version addresses address
  for attempt in {1..35}; do
    public_url=$(sed -nE 's@.*(https://[a-z0-9-]+\.trycloudflare\.com).*@\1@p' "$tunnel_log" | tail -1)
    if [[ -n "$public_url" ]] && grep -q 'Registered tunnel connection' "$tunnel_log"; then break; fi
    kill -0 "$tunnel_pid" 2>/dev/null || return 1
    sleep 1
  done
  [[ -n "$public_url" ]] && grep -q 'Registered tunnel connection' "$tunnel_log" || return 1
  cf_host=${public_url#https://}
  local_version=$(curl -fsS --max-time 5 "$local_url/version" |
    jq -ce 'select(.version and .commit) | [.version,.commit]') || return 1

  echo "Waiting for $cf_host to serve the Mac release."
  deadline=$((SECONDS + 60))
  while (( SECONDS < deadline )) && kill -0 "$tunnel_pid" 2>/dev/null; do
    if public_version=$(curl -fsS --connect-timeout 2 --max-time 4 "$public_url/version" 2>/dev/null) &&
      [[ "$(jq -c '[.version,.commit]' <<< "$public_version")" == "$local_version" ]]; then
      return 0
    fi
    addresses=$(curl -fsSG --max-time 4 https://dns.google/resolve \
      --data-urlencode "name=$cf_host" --data-urlencode type=A |
      jq -r '.Answer[]? | select(.type == 1) | .data') || addresses=
    for address in $addresses; do
      if public_version=$(curl -fsS --connect-timeout 2 --max-time 4 \
        --resolve "$cf_host:443:$address" "$public_url/version" 2>/dev/null) &&
        [[ "$(jq -c '[.version,.commit]' <<< "$public_version")" == "$local_version" ]]; then
        cf_ip=$address
        return 0
      fi
    done
    sleep 2
  done
  echo 'The tunnel registered, but its public version could not be verified.' >&2
  return 1
}

publish_public_link() {
  if [[ -n "$cf_ip" ]]; then printf '%s\n' "$cf_ip" > "$session/cloudflare-ip"; fi
  printf '%s\n' "$public_url" > "$session/public-url"
  printf '\nPublic status: %s/shared/status\nSign-in:      %s/login\n' "$public_url" "$public_url"
  echo 'Cloudflare is serving the local release. Keep this terminal open. Ctrl+C stops this tunnel.'
}

open_demo_pages() {
  if [[ -n "$cf_ip" ]]; then
    open -na 'Google Chrome' --args --user-data-dir="$session/chrome" \
      --host-resolver-rules="MAP $cf_host $cf_ip" "$public_url/shared/status" "$public_url/login" || true
  else
    open "${public_url:-$local_url}/shared/status" "${public_url:-$local_url}/login" || true
  fi
}

if $reconnect; then
  starter_pid=$(cat "$session/pid" 2>/dev/null || true)
  if [[ ! "$starter_pid" =~ ^[0-9]+$ ]] || ! kill -0 "$starter_pid" 2>/dev/null; then
    echo 'Start the demo first with scripts/start-mac-demo.sh.' >&2
    exit 1
  fi
  if [[ -s "$session/public-url" ]] || ! mkdir "$session/tunnel-reconnect"; then
    echo 'This demo already has a public link or a tunnel retry in progress.' >&2
    exit 1
  fi
  umask 077
  tunnel_log="$session/tunnel-reconnect/cloudflare.log"
  tunnel_pid= log_pid= published=false
  cleanup_reconnect() {
    if [[ -n "$tunnel_pid" ]]; then kill "$tunnel_pid" 2>/dev/null || true; fi
    if [[ -n "$log_pid" ]]; then kill "$log_pid" 2>/dev/null || true; fi
    if [[ "$(cat "$session/pid" 2>/dev/null || true)" == "$starter_pid" ]]; then
      if $published; then rm -f "$session/public-url" "$session/cloudflare-ip"; fi
      rm -rf "$session/tunnel-reconnect"
    fi
  }
  trap cleanup_reconnect EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  cloudflared tunnel --protocol http2 --url "$local_url" > "$tunnel_log" 2>&1 &
  tunnel_pid=$!
  tail -n +1 -f "$tunnel_log" &
  log_pid=$!
  if ! verify_public_link; then
    tail -5 "$tunnel_log" >&2
    echo "The existing Mac app is still at $local_url/shared/status." >&2
    exit 1
  fi
  publish_public_link
  published=true
  if $open_browser; then open_demo_pages; fi
  while kill -0 "$starter_pid" 2>/dev/null && kill -0 "$tunnel_pid" 2>/dev/null; do sleep 2; done
  exit 0
fi

docker info --format 'Docker {{.ServerVersion}}'
gh auth status
if lsof -nP -iTCP:18114 -sTCP:LISTEN >/dev/null; then
  echo 'Port 18114 is already in use. Stop the previous demo port-forward first.' >&2
  exit 1
fi
umask 077
mkdir -p "$(dirname "$session")"
if ! mkdir "$session"; then
  echo "A demo session already owns $session. Check the other terminal first." >&2
  exit 1
fi

forward_pid= watcher_pid= tunnel_pid= log_pid= awake_pid=
cleanup() {
  for pid in "$forward_pid" "$watcher_pid" "$tunnel_pid" "$log_pid" "$awake_pid"; do
    if [[ -n "$pid" ]]; then kill "$pid" 2>/dev/null || true; fi
  done
  wait 2>/dev/null || true
  rm -rf "$session"
  echo 'Demo tunnel, watcher, and port-forward stopped.'
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
printf '%s\n' "$$" > "$session/pid"

echo 'Starting the existing K3s cluster.'
docker start k3d-pongo-foemi-local-server-0 k3d-pongo-foemi-local-serverlb
admin="$session/admin.yaml"
watcher="$session/watcher.yaml"
api_port=$(docker port k3d-pongo-foemi-local-serverlb 6443/tcp | sed -n 's/^127\.0\.0\.1://p')
[[ "$api_port" =~ ^[0-9]+$ ]]
docker exec k3d-pongo-foemi-local-server-0 cat /etc/rancher/k3s/k3s.yaml |
  sed "s@127.0.0.1:6443@127.0.0.1:$api_port@" > "$admin"
kubectl --kubeconfig "$admin" -n pongo get deploy,sts
kubectl --kubeconfig "$admin" config view --raw --minify \
  -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' |
  openssl base64 -d -A > "$session/ca.crt"
kubectl --kubeconfig "$watcher" config set-cluster pongo-local \
  --server="https://127.0.0.1:$api_port" --certificate-authority="$session/ca.crt" --embed-certs
token=$(kubectl --kubeconfig "$admin" -n pongo create token pongo-deployer --duration=8h)
kubectl --kubeconfig "$watcher" config set-credentials pongo-deployer --token="$token"
unset token
kubectl --kubeconfig "$watcher" config set-context pongo-local \
  --cluster=pongo-local --user=pongo-deployer --namespace=pongo
kubectl --kubeconfig "$watcher" config use-context pongo-local
kubectl --kubeconfig "$watcher" auth can-i patch deployments.apps -n pongo

start_forward() {
  kubectl --kubeconfig "$admin" -n pongo port-forward --address 127.0.0.1 svc/pongo-web 18114:80 \
    >> "$session/port-forward.log" 2>&1 &
  forward_pid=$!
}
start_forward
KUBECONFIG="$watcher" PONGO_GITHUB_REPO=gitongatonny/pongo-monitoring \
  PONGO_DEPLOY_LOG_DIR="$HOME/.pongo-assessment/deployments" \
  bash "$root/scripts/watch-local-deployments.sh" > "$session/watcher.log" 2>&1 &
watcher_pid=$!
caffeinate -i -w "$$" &
awake_pid=$!

for attempt in {1..25}; do
  if curl -fsS --max-time 2 "$local_url/ready" >/dev/null 2>&1; then break; fi
  if ! kill -0 "$forward_pid" 2>/dev/null || ! kill -0 "$watcher_pid" 2>/dev/null; then
    cat "$session/port-forward.log" "$session/watcher.log"
    exit 1
  fi
  sleep 1
done
echo 'Local release:'
curl -fsS --max-time 5 "$local_url/ready" | jq -e '.status == "ready"' >/dev/null
curl -fsS --max-time 5 "$local_url/version" | jq -e 'select(.version and .commit) | {version,commit}'

tunnel_log="$session/cloudflare.log"
cloudflared tunnel --protocol http2 --url "$local_url" > "$tunnel_log" 2>&1 &
tunnel_pid=$!
tail -n +1 -f "$session/watcher.log" "$session/cloudflare.log" &
log_pid=$!

echo "Local status:  $local_url/shared/status"
if verify_public_link; then
  publish_public_link
else
  tail -5 "$session/cloudflare.log" >&2
  kill "$tunnel_pid" 2>/dev/null || true
  tunnel_pid= public_url= cf_ip=
  echo 'Cloudflare could not provide a verified link. Pongo and the watcher are still running locally.' >&2
fi

if $open_browser; then open_demo_pages; fi

while kill -0 "$watcher_pid" 2>/dev/null; do
  if [[ -n "$tunnel_pid" ]] && ! kill -0 "$tunnel_pid" 2>/dev/null; then
    rm -f "$session/public-url" "$session/cloudflare-ip"
    tunnel_pid=
    echo 'Cloudflare disconnected. Pongo and the watcher are still running locally.' >&2
  fi
  if ! kill -0 "$forward_pid" 2>/dev/null; then
    echo 'Reconnecting the port-forward after the web Pod changed.'
    start_forward
  fi
  sleep 2
done
echo 'The watcher exited. See its terminal output above.' >&2
exit 1
