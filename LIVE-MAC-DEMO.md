# Pongo live demo on my Mac

**Use this with the Live Deck in `Desktop/CI-CD`.** Start the services before screen sharing. Show the published `v1.2.0` baseline, use slide 12 to make the homepage edit live, then verify the rollout before the Thank You slide.

Rehearsed on 2 December 2026. The watcher authenticated, the local and public checks returned `v1.2.0`, and the signed-in Cloudflare page showed **Overview**. This network needed the DNS fallback below. The edited image passed Trivy and rolled out successfully in an isolated cluster.

## Two-terminal shortcut

Open Docker Desktop first. In Terminal 1, start the existing K3s app, watcher, port-forward, and Cloudflare together. The script streams each log into this terminal and opens the status and sign-in pages. It uses a separate Chrome window if the Mac needs the DNS fallback. Keep Terminal 1 running through the release.

```bash
cd "$HOME/Documents/GitHub/pongo-monitoring"
bash scripts/start-mac-demo.sh --open
```

Before screen sharing, copy the operator code to the clipboard. Use it for **Access code** on the sign-in page.

```bash
kubectl --kubeconfig "$HOME/.pongo-assessment/live-session/admin.yaml" -n pongo \
  get secret pongo-secrets -o jsonpath='{.data.ACCESS_CODE}' | base64 -D | pbcopy
```

On slide 12, use Terminal 2. The preview prints the two-file diff. The deploy command makes that exact change in a separate worktree, opens a PR, watches the checks, merges when GitHub allows it, and verifies the new release locally and through Cloudflare. Both commands print their progress as they run.

```bash
cd "$HOME/Documents/GitHub/pongo-monitoring"
bash scripts/release-live-demo.sh --preview v1.2.1
```

```bash
bash scripts/release-live-demo.sh --deploy v1.2.1
```

If you already opened the two-file release PR by hand, or need to resume after a PR was created, replace `PR_NUMBER` with its number and use the same version as in that PR.

```bash
bash scripts/release-live-demo.sh --merge PR_NUMBER v1.2.1
```

If GitHub requires a review or a check fails, the release command stops and shows the relevant PR or workflow. Resolve the check or review and resume with `--merge`. After verification, refresh the signed-in homepage and show **Service Health Overview**. Press `Ctrl+C` in Terminal 1 when the public link is no longer needed.

If Cloudflare fails to provide a verified link, Terminal 1 keeps the local app and watcher running. Leave it open and run this in a separate terminal to retry the public link. Keep the retry terminal open once it prints the URL.

```bash
cd "$HOME/Documents/GitHub/pongo-monitoring"
bash scripts/start-mac-demo.sh --reconnect --open
```

If you need to proceed with the GitHub release and verify it locally, run:

```bash
bash scripts/release-live-demo.sh --local --deploy v1.2.1
```

## 1. Before screen sharing

Open Docker Desktop. Open four Terminal tabs named **A Watcher**, **B Port-forward**, **C Cloudflare**, **D Demo**. Type `bash` and press Enter once in each tab. Run each block in the tab indicated. This Mac already has the K3s cluster and its PostgreSQL data.

### A · Start the existing cluster and watcher

```bash
(
  set -euo pipefail
  cd "$HOME/Documents/GitHub/pongo-monitoring"
  docker info --format 'Docker {{.ServerVersion}}'
  docker start k3d-pongo-foemi-local-server-0 k3d-pongo-foemi-local-serverlb >/dev/null
  gh auth status

  umask 077
  mkdir -p "$HOME/.pongo-assessment"
  chmod 700 "$HOME/.pongo-assessment"
  ADMIN="$HOME/.pongo-assessment/admin.yaml"
  WATCHER="$HOME/.pongo-assessment/watcher.yaml"
  API_PORT=$(docker port k3d-pongo-foemi-local-serverlb 6443/tcp | sed -n 's/^127\.0\.0\.1://p')
  [[ "$API_PORT" =~ ^[0-9]+$ ]]
  docker exec k3d-pongo-foemi-local-server-0 cat /etc/rancher/k3s/k3s.yaml |
    sed "s@127.0.0.1:6443@127.0.0.1:$API_PORT@" > "$ADMIN"
  chmod 600 "$ADMIN"
  kubectl --kubeconfig "$ADMIN" -n pongo get deploy,sts
  API=$(kubectl --kubeconfig "$ADMIN" config view --minify -o jsonpath='{.clusters[0].cluster.server}')
  CA=$(mktemp)
  trap 'rm -f "$CA"' EXIT
  kubectl --kubeconfig "$ADMIN" config view --raw --minify \
    -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | openssl base64 -d -A > "$CA"
  kubectl --kubeconfig "$WATCHER" config set-cluster pongo-local \
    --server="$API" --certificate-authority="$CA" --embed-certs
  kubectl --kubeconfig "$WATCHER" config set-credentials pongo-deployer \
    --token="$(kubectl --kubeconfig "$ADMIN" -n pongo create token pongo-deployer --duration=8h)"
  kubectl --kubeconfig "$WATCHER" config set-context pongo-local \
    --cluster=pongo-local --user=pongo-deployer --namespace=pongo
  kubectl --kubeconfig "$WATCHER" config use-context pongo-local
  chmod 600 "$WATCHER"
  kubectl --kubeconfig "$WATCHER" auth can-i patch deployments.apps -n pongo
  KUBECONFIG="$WATCHER" PONGO_DEPLOY_LOG_DIR="$HOME/.pongo-assessment/deployments" \
    bash scripts/watch-local-deployments.sh
)
```

Leave the watcher running. Expect `Watching gitongatonny/pongo-monitoring for local K3s deployments`. If it says another watcher is active, use the existing watcher window.

### B · Port-forward the Kubernetes web Service

```bash
kubectl --kubeconfig "$HOME/.pongo-assessment/admin.yaml" -n pongo \
  port-forward --address 127.0.0.1 svc/pongo-web 18114:80
```

Expect `Forwarding from 127.0.0.1:18114`. Leave the tab open. If it ends when a web Pod is replaced, rerun this block on the same port.

### C · Start the public HTTPS tunnel

```bash
umask 077
caffeinate -i cloudflared tunnel --protocol http2 --url http://127.0.0.1:18114 2>&1 |
  tee "$HOME/.pongo-assessment/quick-tunnel.log"
```

Leave this running and wait for `Registered tunnel connection`. Cloudflare prints a fresh `trycloudflare.com` hostname every time the process starts. [Cloudflare Quick Tunnels](https://developers.cloudflare.com/tunnel/get-started/quick-tunnels/)

### D · Check `v1.2.0` and sign in privately

```bash
cd "$HOME/Documents/GitHub/pongo-monitoring"
REPO=gitongatonny/pongo-monitoring
LOCAL_URL=http://127.0.0.1:18114
BASELINE_SHA=7e6e0915aa9d00cdeb457e0ae03b00fa45d40121
PUBLIC_URL=$(sed -nE 's@.*(https://[a-z0-9-]+\.trycloudflare\.com).*@\1@p' \
  "$HOME/.pongo-assessment/quick-tunnel.log" | tail -1)
printf '%s\n' "$PUBLIC_URL"
bash scripts/verify-release.sh "$LOCAL_URL" v1.2.0 "$BASELINE_SHA"
curl --retry 5 --retry-all-errors --retry-delay 2 --max-time 10 -fsS "$PUBLIC_URL/version" | jq
open "$PUBLIC_URL/shared/status" "$PUBLIC_URL/login"
```

If the hostname is empty, give Terminal C time to connect and repeat the block. If only the public check fails, use the troubleshooting steps at the end. Keep **D** open so the URL and variables remain available.

Copy the access code to the clipboard without printing it. Paste it into **Access code** on `/login` and sign in before sharing your screen. Show `/` from the signed-in window and give the lecturer `/shared/status` for anonymous viewing.

```bash
set -o pipefail
kubectl --kubeconfig "$HOME/.pongo-assessment/admin.yaml" -n pongo \
  get secret pongo-secrets -o jsonpath='{.data.ACCESS_CODE}' | base64 -D | pbcopy
```

## 2. What to show before the live edit

1. Start with the **Live Deck**. Explain that Pongo checks websites and APIs, stores the results in PostgreSQL, and shows health and history. The Mac runs Docker and K3s. The watcher polls GitHub over HTTPS. Cloudflare routes browser traffic to this Mac through the web Service port-forward.
2. Show the signed-in **Overview** heading and tab title, the public status page, and the baseline `/version`. Show the three published image versions and match `v1.2.0` to its successful workflow.
3. On slide 11 show the recorded red browser test, the passing correction, and the successful release. Explain that the failed test stopped publication. Switch to Terminal D on slide 12 to make the new homepage change.

```bash
open 'https://github.com/gitongatonny/pongo-monitoring/pkgs/container/pongo-monitoring/versions'
open 'https://github.com/gitongatonny/pongo-monitoring/actions/runs/45147300788'
open 'https://github.com/gitongatonny/pongo-monitoring/actions/runs/45136419677'
open 'https://github.com/gitongatonny/pongo-monitoring/actions/runs/45136980714'
```

If asked to open the source, use [PAGE-MAP.md](PAGE-MAP.md). The pipeline is in [`.github/workflows/ci.yml`](.github/workflows/ci.yml), the image build in [`Dockerfile`](Dockerfile), the web Service and Deployment in [`k8s/web.yaml`](k8s/web.yaml), and the local polling logic in [`scripts/watch-local-deployments.sh`](scripts/watch-local-deployments.sh).

## 3. Make the homepage change live in Terminal D

Check the tag first. The expected result for an unused tag is `not found` or `manifest unknown`. If the tag exists, set `VERSION` to the next unused patch version and repeat the check. An authentication or network error leaves the tag status unknown.

```bash
VERSION=v1.2.1
docker buildx imagetools inspect "ghcr.io/$REPO:$VERSION"
```

Create a separate release worktree from current `main` to keep the assessment checkout open. You can prepare the worktree and install its lockfile before screen sharing. Make the actual edits on slide 12. Open the two files and point to the existing `Overview` values first.

```bash
BRANCH="demo/homepage-$VERSION"
git fetch origin main
DEMO_DIR=$(mktemp -d /tmp/pongo-live-release.XXXXXX)
git worktree add -b "$BRANCH" "$DEMO_DIR" origin/main && cd "$DEMO_DIR"
bun install --frozen-lockfile --ignore-scripts
open -e src/app/page.tsx release.json
```

The two places in [`src/app/page.tsx`](src/app/page.tsx) are `metadata.title` near the top of the file and `<PageHeading title="Overview">` in the page body. Set both to `Service Health Overview`. Bump [`release.json`](release.json) to `$VERSION`. Paste this block to make all three replacements and show the diff.

```bash
python3 - "$VERSION" <<'PY'
import json
from pathlib import Path
import sys

page = Path("src/app/page.tsx")
source = page.read_text()
for before, after in (
    ('  title: "Overview",', '  title: "Service Health Overview",'),
    ('        title="Overview"', '        title="Service Health Overview"'),
):
    if source.count(before) != 1:
        raise SystemExit(f"Check the source before editing: {before}")
    source = source.replace(before, after, 1)
release = Path("release.json")
release_data = json.loads(release.read_text())
release_data["version"] = sys.argv[1]
page.write_text(source)
release.write_text(json.dumps(release_data, indent=2) + "\n")
PY
git diff --check
git diff -- src/app/page.tsx release.json
```

## 4. Push, review, and deploy

The Actions variable sets the canonical URL the new image reports in the status APIs. Keep this Quick Tunnel running through the release. Run the block from the release worktree after reviewing the diff.

```bash
gh variable set PONGO_PUBLIC_URL -R "$REPO" --body "$PUBLIC_URL" &&
  git add src/app/page.tsx release.json &&
  CI=true git commit -m 'feat: rename the Pongo homepage heading and title' &&
  git push -u origin "$BRANCH" &&
  gh pr create -R "$REPO" --base main --head "$BRANCH" --fill
PR_NUMBER=$(gh pr view "$BRANCH" -R "$REPO" --json number --jq .number)
gh pr view "$PR_NUMBER" -R "$REPO" --web
```

Wait for **Quality and unit tests**, **Browser tests**, and **Build and scan image** in the PR’s Checks tab. After the checks appear, the terminal can watch them too.

```bash
gh pr checks "$PR_NUMBER" -R "$REPO" --watch --fail-fast
```

After the checks pass and any required review is complete, merge. The new `main` run builds and scans again, publishes the versioned image, and queues the watcher. Show the watcher’s migration and rollout output in Terminal A.

```bash
gh pr merge "$PR_NUMBER" -R "$REPO" --merge
MERGE_SHA=$(gh pr view "$PR_NUMBER" -R "$REPO" --json mergeCommit --jq .mergeCommit.oid)
printf 'Merge commit %s\n' "$MERGE_SHA"
gh run list -R "$REPO" --workflow ci.yml --branch main --event push --commit "$MERGE_SHA"
```

If the run is still being created, wait a few seconds and repeat the `gh run list` command. Use this block after it appears.

```bash
RUN_ID=$(gh run list -R "$REPO" --workflow ci.yml --branch main --event push --commit "$MERGE_SHA" \
  --limit 1 --json databaseId --jq '.[0].databaseId // empty')
test -n "$RUN_ID" && gh run view "$RUN_ID" -R "$REPO" --web
test -n "$RUN_ID" && gh run watch "$RUN_ID" -R "$REPO" --exit-status
```

## 5. Show the change live and close

After the watcher reports success, restart B if needed. Run this in D. Show the matching version and merge SHA and compare the two running images with the publish job’s digest. Refresh the signed-in browser tab at `/` and show **Service Health Overview** in the large heading and title. Then return to the Thank You slide.

```bash
bash scripts/verify-release.sh "$LOCAL_URL" "$VERSION" "$MERGE_SHA"
bash scripts/verify-release.sh "$PUBLIC_URL" "$VERSION" "$MERGE_SHA"
kubectl --kubeconfig "$HOME/.pongo-assessment/admin.yaml" -n pongo \
  get deploy/pongo-web deploy/pongo-scheduler \
  -o 'custom-columns=NAME:.metadata.name,READY:.status.readyReplicas,IMAGE:.spec.template.spec.containers[0].image'
curl -fsS "$PUBLIC_URL/shared/status/status.json" | jq -r '.page.url'
```

Save the PR URL, main workflow URL, and public version output. Stop C, B, and A with `Ctrl+C` when the public link is no longer needed. Docker can keep the app running locally.

## If a live step stalls

- **Public URL gives a 502.** Check B and reopen the same port-forward if it ended. Leave C running to keep the hostname.
- **The hostname fails to resolve.** Keep C running and try a different network, such as your phone hotspot. The Mac’s resolver returned this error during rehearsal while the public name worked. Use the tested fallback below for this Mac if the current network still fails.
- **Deployment stays queued.** Confirm A is still watching and its credentials are current. If the workflow timed out after publishing, use **Re-run failed jobs** so the deploy job can create a fresh request for the same published digest.
- **A required check fails.** Open the failed job. The gate protects the running version. If the rollout is still pending at the end of the presentation, show the in-progress run and report its actual state.

### DNS fallback for this Mac

Run in D while the tunnel is still connected. This looks up only the tunnel hostname through public DNS, leaves the Mac’s DNS settings alone, and opens a separate Chrome profile for the demo. Continue using that signed-in Chrome window for the final refresh. To return to normal terminal resolution, run `unset -f curl`.

```bash
CF_HOST=${PUBLIC_URL#https://}
CF_IP=$(command curl -fsSG --max-time 10 https://dns.google/resolve \
  --data-urlencode "name=$CF_HOST" --data-urlencode type=A |
  jq -er '[.Answer[] | select(.type == 1) | .data][0]')
export CF_HOST CF_IP
curl() { command curl --resolve "$CF_HOST:443:$CF_IP" "$@"; }
export -f curl
bash scripts/verify-release.sh "$PUBLIC_URL" v1.2.0 "$BASELINE_SHA"
CHROME_PROFILE=$(mktemp -d /tmp/pongo-demo-chrome.XXXXXX)
open -na 'Google Chrome' --args --user-data-dir="$CHROME_PROFILE" \
  --host-resolver-rules="MAP $CF_HOST $CF_IP" "$PUBLIC_URL/login" "$PUBLIC_URL/shared/status"
```
