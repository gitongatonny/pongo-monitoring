# Pongo demo from a fresh clone

Use this on the lecturer’s laptop. A read-only clone can run the app and reproduce the published `v1.2.0` deployment. An automated release also requires GitHub permission to push and merge into the target repository, plus a watcher with Actions read and Deployments write access.

Rehearsed from a clean clone on Apple Silicon on 2 December 2026. The Bun preview and scheduler ran, the published image deployed to a fresh cluster, and the isolated rollout showed the new heading, tab title, and version.

## 1. Clone the assessment branch

Run the commands in Bash. Install Git first, and run later terminal blocks from the clone when they use repo files.

```bash
git clone --branch docs/assessment-reproduction https://github.com/gitongatonny/pongo-monitoring.git
cd pongo-monitoring
DEMO_REPO_DIR=$PWD
printf 'Repo folder: %s\n' "$DEMO_REPO_DIR"
```

### Quick local preview on either CPU architecture

Install [Bun](https://bun.com/docs/installation). This starts a local source preview with SQLite. For the Cloudflare URL and release proof, continue to the Kubernetes path.

```bash
test -f .env || cp .env.example .env
bun install --frozen-lockfile
bun run db:sqlite:migrate
bun run dev --hostname 127.0.0.1 --port 3000
```

Open `http://127.0.0.1:3000`. To collect monitoring results, run `bun run scheduler` from the clone in another terminal. Stop the preview before closing its terminal.

## 2. Reproduce `v1.2.0` in Kubernetes

The published image is Linux ARM64. Use Docker Desktop on Apple Silicon or Docker Engine on Linux ARM64 for this workflow. Install Docker, kubectl, k3d, jq, OpenSSL, and cloudflared. On a Mac with Homebrew, install the CLI tools with the command below. [k3d installation](https://k3d.io/stable/#installation) · [Cloudflare downloads](https://developers.cloudflare.com/tunnel/downloads/)

```bash
brew install k3d kubectl jq gh cloudflared
```

In your clone, check that Docker is running. The next block creates a dedicated cluster and leaves the default Kubernetes context alone. Choose and remember a new access code at the prompt. On a laptop where the cluster already exists, use the existing kubeconfig and Secrets.

```bash
docker info --format '{{.Architecture}}'
umask 077
mkdir -p "$HOME/.pongo-assessment-fresh"
chmod 700 "$HOME/.pongo-assessment-fresh"
export KUBECONFIG="$HOME/.pongo-assessment-fresh/admin.yaml"
k3d cluster create pongo-assessor --api-port 127.0.0.1:16443 \
  --kubeconfig-update-default=false --kubeconfig-switch-context=false --wait
k3d kubeconfig get pongo-assessor > "$KUBECONFIG"
chmod 600 "$KUBECONFIG"
kubectl apply -f k8s/namespace.yaml -f k8s/deployer-rbac.yaml

DB_PASSWORD=$(openssl rand -hex 24)
read -r -s -p 'Choose a Pongo access code: ' ACCESS_CODE
printf '\n'
kubectl -n pongo create secret generic pongo-secrets \
  --from-literal="POSTGRES_PASSWORD=$DB_PASSWORD" \
  --from-literal="DATABASE_URL=postgres://pongo:$DB_PASSWORD@postgres:5432/pongo" \
  --from-literal="ACCESS_CODE=$ACCESS_CODE" \
  --from-literal="SESSION_SECRET=$(openssl rand -hex 32)" \
  --from-literal="SCHEDULER_SECRET=$(openssl rand -hex 32)"
unset ACCESS_CODE DB_PASSWORD
kubectl apply -f k8s/postgres.yaml
kubectl -n pongo rollout status sts/postgres --timeout=240s
```

Deploy the published image with the Kubernetes manifests from its source commit. The script runs the migration and verifies that the web and scheduler Deployments use the requested digest. [Verified release evidence](docs/evidence/hosted-releases.md)

```bash
BASELINE_SHA=7e6e0915aa9d00cdeb457e0ae03b00fa45d40121
BASELINE_IMAGE=ghcr.io/gitongatonny/pongo-monitoring@sha256:b75e4168b3db475be8ff352ed7d4d257af137e7654eec15c1c31c0d1635fcb1d
BASELINE_DIR=$(mktemp -d)
git archive "$BASELINE_SHA" k8s | tar -xf - -C "$BASELINE_DIR"
PONGO_MANIFEST_DIR="$BASELINE_DIR/k8s" bash scripts/deploy.sh "$BASELINE_IMAGE" v1.2.0 "$BASELINE_SHA"
```

## 3. Serve the app and get the Cloudflare URL

**Terminal B · Port-forward.** Leave it open. If it ends during a rollout, rerun the block on the same port.

```bash
kubectl --kubeconfig "$HOME/.pongo-assessment-fresh/admin.yaml" -n pongo \
  port-forward --address 127.0.0.1 svc/pongo-web 18114:80
```

**Terminal C · Cloudflare.** Leave this open after it prints `Registered tunnel connection` and the temporary HTTPS hostname.

```bash
umask 077
cloudflared tunnel --protocol http2 --url http://127.0.0.1:18114 2>&1 |
  tee "$HOME/.pongo-assessment-fresh/quick-tunnel.log"
```

**Terminal D · See the baseline.** Use the same terminal for the Git commands later. Run from the clone. Both `/version` responses should give `v1.2.0`. Open the public `/login` route and sign in with the access code you chose. Share `/shared/status` for anonymous viewing.

```bash
LOCAL_URL=http://127.0.0.1:18114
PUBLIC_URL=$(sed -nE 's@.*(https://[a-z0-9-]+\.trycloudflare\.com).*@\1@p' \
  "$HOME/.pongo-assessment-fresh/quick-tunnel.log" | tail -1)
bash scripts/verify-release.sh "$LOCAL_URL" v1.2.0 7e6e0915aa9d00cdeb457e0ae03b00fa45d40121
curl --retry 5 --retry-all-errors --retry-delay 2 --max-time 10 -fsS "$PUBLIC_URL/version" | jq
printf 'Sign in: %s/login\nPublic status: %s/shared/status\n' "$PUBLIC_URL" "$PUBLIC_URL"
```

If a public check fails with a 502, check the local port-forward. If local DNS fails to resolve the new hostname, wait briefly and test on a different network. Keep the tunnel process open so the hostname stays the same. [Cloudflare Quick Tunnels](https://developers.cloudflare.com/tunnel/get-started/quick-tunnels/)

## 4. Run an automated release with write access

Use the original repo if you have merge access. For a fork, set `origin` to the fork, enable Actions and merge commits, and use the fork’s lowercase `owner/repo` in the watcher and release terminal. If the fork’s package is private, create the `pongo-ghcr` pull Secret before deploying its releases. Run one watcher per target repository so deployment requests go to the intended cluster. [GHCR pull credentials and watcher permissions](docs/foemi-deployment.md#create-and-configure-a-local-cluster)

**Terminal A · Watcher.** Run from the clone after `gh auth login`. Use the account with Actions read and Deployments write access. The script records the migration, rollouts, and health and version checks.

```bash
REPO=gitongatonny/pongo-monitoring
gh auth status
umask 077
ADMIN="$HOME/.pongo-assessment-fresh/admin.yaml"
WATCHER="$HOME/.pongo-assessment-fresh/watcher.yaml"
API=$(kubectl --kubeconfig "$ADMIN" config view --minify -o jsonpath='{.clusters[0].cluster.server}')
CA=$(mktemp)
kubectl --kubeconfig "$ADMIN" config view --raw --minify \
  -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | openssl base64 -d -A > "$CA"
kubectl --kubeconfig "$WATCHER" config set-cluster pongo-local \
  --server="$API" --certificate-authority="$CA" --embed-certs
kubectl --kubeconfig "$WATCHER" config set-credentials pongo-deployer \
  --token="$(kubectl --kubeconfig "$ADMIN" -n pongo create token pongo-deployer --duration=8h)"
kubectl --kubeconfig "$WATCHER" config set-context pongo-local \
  --cluster=pongo-local --user=pongo-deployer --namespace=pongo
kubectl --kubeconfig "$WATCHER" config use-context pongo-local
rm -f "$CA"
KUBECONFIG="$WATCHER" PONGO_GITHUB_REPO="$REPO" \
  PONGO_DEPLOY_LOG_DIR="$HOME/.pongo-assessment-fresh/deployments" bash scripts/watch-local-deployments.sh
```

**Terminal D · Edit.** Start from the latest `main`. Check the tag first. `not found` or `manifest unknown` means the tag is available. If it already exists, select a fresh patch version. If using the fork, ensure both `REPO` and `origin` point to it.

```bash
REPO=gitongatonny/pongo-monitoring
VERSION=v1.2.1
docker buildx imagetools inspect "ghcr.io/$REPO:$VERSION"
```

```bash
BRANCH="demo/homepage-$VERSION"
git fetch origin main
git switch -c "$BRANCH" origin/main
bun install --frozen-lockfile --ignore-scripts
```

In [`src/app/page.tsx`](src/app/page.tsx), change `metadata.title` and the `title` prop on `<PageHeading>` from `Overview` to `Service Health Overview`. Set the version in [`release.json`](release.json). With Python 3 installed, this block makes the three edits and shows the exact diff.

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

**Terminal D · Push and deploy.** The Actions variable sets the new image’s canonical status URLs. Wait for the three PR checks to pass before merging. A repo owner can set the variable if your account lacks access.

```bash
gh variable set PONGO_PUBLIC_URL -R "$REPO" --body "$PUBLIC_URL" &&
  git add src/app/page.tsx release.json &&
  CI=true git commit -m 'feat: rename the Pongo homepage heading and title' &&
  git push -u origin "$BRANCH" &&
  gh pr create -R "$REPO" --base main --head "$BRANCH" --fill
PR_NUMBER=$(gh pr view "$BRANCH" -R "$REPO" --json number --jq .number)
gh pr view "$PR_NUMBER" -R "$REPO" --web
```

```bash
gh pr checks "$PR_NUMBER" -R "$REPO" --watch --fail-fast
```

After any required review:

```bash
gh pr merge "$PR_NUMBER" -R "$REPO" --merge
MERGE_SHA=$(gh pr view "$PR_NUMBER" -R "$REPO" --json mergeCommit --jq .mergeCommit.oid)
gh run list -R "$REPO" --workflow ci.yml --branch main --event push --commit "$MERGE_SHA"
```

Wait for the new `main` run to appear. Show its **Publish scanned image** and **Request and verify local K3s deployment** jobs and the watcher logs.

```bash
RUN_ID=$(gh run list -R "$REPO" --workflow ci.yml --branch main --event push --commit "$MERGE_SHA" \
  --limit 1 --json databaseId --jq '.[0].databaseId // empty')
test -n "$RUN_ID" && gh run watch "$RUN_ID" -R "$REPO" --exit-status
```

After rollout, restart the port-forward if it ended and verify the live version. Refresh the signed-in homepage and show the new heading and browser tab.

```bash
bash scripts/verify-release.sh "$LOCAL_URL" "$VERSION" "$MERGE_SHA"
bash scripts/verify-release.sh "$PUBLIC_URL" "$VERSION" "$MERGE_SHA"
kubectl --kubeconfig "$HOME/.pongo-assessment-fresh/admin.yaml" -n pongo get deploy,pods -o wide
```

For the assessor, open the [three published versions](https://github.com/gitongatonny/pongo-monitoring/pkgs/container/pongo-monitoring/versions), the [recorded failed test and correction](docs/evidence/ci-failure.md), and the [page source map](PAGE-MAP.md). Stop the watcher, port-forward, and tunnel with `Ctrl+C` when finished. To keep the reproduced app for another session, leave the cluster and its PostgreSQL volume in place.
