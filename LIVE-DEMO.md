# Pongo live demo

Show `v1.2.0` on the running app. Change the signed-in homepage heading and tab title from **Overview** to **Service Health Overview**. Merge the release PR, then verify the new version through the same Cloudflare URL. [Three published versions](https://github.com/gitongatonny/pongo-monitoring/pkgs/container/pongo-monitoring/versions)

**Before assessment day.** The latest checks found a high-severity issue in `ws@8.22.1`. A fresh image scan can block the release until `package.json` and `bun.lock` resolve `ws` to a patched version (`8.23.0` or later in the `8.x` series). Land that dependency fix in a separate PR and confirm **Build and scan image** passes before the live change. Keep `release.json` at `v1.2.0` for that prep PR. The existing image can still be used for the baseline. [Failing scan](https://github.com/gitongatonny/pongo-monitoring/actions/runs/46883748250) · [Upstream advisory](https://github.com/advisories/GHSA-37g9-w4hg-h9qr)

For that prep PR, add `"ws": "8.23.0"` to the existing `overrides` object in `package.json`, then run `bun install --lockfile-only --ignore-scripts`. Check that `bun.lock` resolves `ws@8.23.0` and commit the two dependency files.

## 1. Start the app

Use Bash for these commands. Run Git and script commands from the repo root. Start Docker Desktop on the deployment Mac. Run the **existing cluster** block on Tonny’s Mac or the **fresh clone** block on a new laptop. Keep the GitHub credentials and app access code private.

### Existing cluster on Tonny’s Mac

```bash
cd ~/Documents/GitHub/pongo-monitoring
docker info --format '{{.ServerVersion}}'
docker start k3d-pongo-foemi-local-server-0 k3d-pongo-foemi-local-serverlb
umask 077
mkdir -p "$HOME/.pongo-assessment"
ADMIN="$HOME/.pongo-assessment/admin.yaml"
API_PORT=$(docker port k3d-pongo-foemi-local-serverlb 6443/tcp | sed -n 's/^127\.0\.0\.1://p')
docker exec k3d-pongo-foemi-local-server-0 cat /etc/rancher/k3s/k3s.yaml |
  sed "s@127.0.0.1:6443@127.0.0.1:$API_PORT@" > "$ADMIN"
chmod 600 "$ADMIN"
kubectl --kubeconfig "$ADMIN" -n pongo get deploy,sts
```

### Fresh clone on the lecturer’s laptop

```bash
git clone --branch docs/assessment-reproduction https://github.com/gitongatonny/pongo-monitoring.git
cd pongo-monitoring
```

**Quick local preview on ARM64 or x86-64.** Install [Bun](https://bun.sh/), then run:

```bash
test -f .env || cp .env.example .env
bun install --frozen-lockfile
bun run db:sqlite:migrate
bun run dev --hostname 127.0.0.1 --port 3000
```

Run `bun run scheduler` in a second terminal for monitor history, and open `http://127.0.0.1:3000`. This is a source preview with SQLite. Use the K3s path below for the deployed release and public link.

**Reproduce the K3s deployment on Apple Silicon or Linux ARM64.** Install Docker, k3d, kubectl, jq, OpenSSL, GitHub CLI and cloudflared. Run this from the fresh clone. Create a new access code when prompted.

```bash
umask 077
mkdir -p "$HOME/.pongo-assessment"
export KUBECONFIG="$HOME/.pongo-assessment/admin.yaml"
k3d cluster create pongo-foemi-local --api-port 127.0.0.1:16443 \
  --kubeconfig-update-default=false --kubeconfig-switch-context=false --wait
k3d kubeconfig get pongo-foemi-local > "$KUBECONFIG"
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

BASELINE_SHA=7e6e0915aa9d00cdeb457e0ae03b00fa45d40121
BASELINE_IMAGE=ghcr.io/gitongatonny/pongo-monitoring@sha256:b75e4168b3db475be8ff352ed7d4d257af137e7654eec15c1c31c0d1635fcb1d
BASELINE_DIR=$(mktemp -d)
git archive "$BASELINE_SHA" k8s | tar -xf - -C "$BASELINE_DIR"
PONGO_MANIFEST_DIR="$BASELINE_DIR/k8s" bash scripts/deploy.sh "$BASELINE_IMAGE" v1.2.0 "$BASELINE_SHA"
```

The published image is public. A private fork’s GHCR package needs the [`pongo-ghcr` pull Secret](docs/foemi-deployment.md#create-and-configure-a-local-cluster). For an automated release, use an account with merge access to this repo, or use your own fork with Actions enabled, merge commits allowed, and your own local watcher. A read-only clone can reproduce the baseline and view the release evidence.

## 2. Open the local app and get the Cloudflare link

**Terminal A · Port-forward.** Leave this open. Use this same command if a web Pod is replaced during rollout and the port-forward exits.

```bash
kubectl --kubeconfig "$HOME/.pongo-assessment/admin.yaml" -n pongo \
  port-forward --address 127.0.0.1 svc/pongo-web 18114:80
```

**Terminal B · Quick Tunnel.** Leave this open and copy the HTTPS hostname it prints. This is a temporary public URL for the app running in Kubernetes on the laptop. [Cloudflare Quick Tunnels](https://developers.cloudflare.com/tunnel/get-started/quick-tunnels/)

```bash
cloudflared tunnel --url http://127.0.0.1:18114
```

**Terminal C · Verify the baseline.** Substitute the actual hostname. Open `/login` on that hostname and sign in before sharing the screen. The signed-in homepage at `/` shows **Overview**. Share `/shared/status` for anonymous viewing.

```bash
LOCAL_URL=http://127.0.0.1:18114
PUBLIC_URL=https://YOUR-HOSTNAME.trycloudflare.com
curl -fsS "$LOCAL_URL/version" | jq
curl -fsS "$PUBLIC_URL/version" | jq
```

For the upcoming build’s canonical status API links, set the repository’s `PONGO_PUBLIC_URL` to `$PUBLIC_URL` before starting CI. Keep the same tunnel process through the release.

## 3. Start the deployment watcher before merging

**Terminal D · Watcher.** Run from the repo root. Use the GitHub login that has Actions read and Deployments write access. If using your own fork, replace `PONGO_GITHUB_REPO` with its `owner/repo`. Run the kubeconfig setup before sharing your screen.

```bash
gh auth status
umask 077
ADMIN="$HOME/.pongo-assessment/admin.yaml"
WATCHER="$HOME/.pongo-assessment/watcher.yaml"
API=$(kubectl --kubeconfig "$ADMIN" config view --minify -o jsonpath='{.clusters[0].cluster.server}')
CA=$(mktemp)
kubectl --kubeconfig "$ADMIN" config view --raw --minify \
  -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | openssl base64 -d -A > "$CA"
kubectl --kubeconfig "$WATCHER" config set-cluster pongo-local --server="$API" --certificate-authority="$CA" --embed-certs
kubectl --kubeconfig "$WATCHER" config set-credentials pongo-deployer \
  --token="$(kubectl --kubeconfig "$ADMIN" -n pongo create token pongo-deployer --duration=8h)"
kubectl --kubeconfig "$WATCHER" config set-context pongo-local --cluster=pongo-local --user=pongo-deployer --namespace=pongo
kubectl --kubeconfig "$WATCHER" config use-context pongo-local
chmod 600 "$WATCHER"
rm -f "$CA"
PONGO_GITHUB_REPO=gitongatonny/pongo-monitoring KUBECONFIG="$WATCHER" bash scripts/watch-local-deployments.sh
```

## 4. Make the live homepage change

In **Terminal C**, select an unused GHCR tag. Use your fork’s `owner/repo` and Git remote if you are releasing from a fork. If `imagetools inspect` finds the tag, select another before creating the branch. An authentication or network error leaves its availability unknown.

```bash
REPO=gitongatonny/pongo-monitoring
VERSION=v1.2.1
docker buildx imagetools inspect "ghcr.io/$REPO:$VERSION"
BRANCH="demo/homepage-$VERSION"
git fetch origin
git switch -c "$BRANCH" origin/main
```

**Edit [`src/app/page.tsx`](src/app/page.tsx) in two places.** The first changes the browser-tab title. The second changes the visible heading on `/`. Keep the surrounding props as they are.

```diff
 export const metadata: Metadata = {
-  title: "Overview",
+  title: "Service Health Overview",
   description: "Current monitor health, alerts and service performance",
 };
```

```diff
       <PageHeading
-        title="Overview"
+        title="Service Health Overview"
```

**Edit [`release.json`](release.json)** and set `version` to the tag you selected, for example:

```json
{
  "version": "v1.2.1"
}
```

```bash
# Set this before the PR build if you want the status API to use the tunnel URL.
gh variable set PONGO_PUBLIC_URL -R "$REPO" --body "$PUBLIC_URL"
git diff --check
git diff -- src/app/page.tsx release.json
git add src/app/page.tsx release.json
git commit -m "feat: rename the Pongo homepage heading and title"
git push -u origin "$BRANCH"
gh pr create -R "$REPO" --base main --head "$BRANCH" --fill
PR_NUMBER=$(gh pr view "$BRANCH" -R "$REPO" --json number --jq .number)
gh pr checks "$PR_NUMBER" -R "$REPO" --watch
```

Once the checks and any required approval pass, use **Create a merge commit** on the PR. GitHub builds and scans the merged revision, publishes it to GHCR, and queues the watcher. Open the `main` run and show its publish and deployment jobs.

```bash
gh pr merge "$PR_NUMBER" -R "$REPO" --merge  # Or merge in the browser.
MERGE_SHA=$(gh pr view "$PR_NUMBER" -R "$REPO" --json mergeCommit --jq .mergeCommit.oid)
gh run list -R "$REPO" --workflow ci.yml --branch main --event push --commit "$MERGE_SHA"
```

Run the last command again if GitHub is still creating the run. Continue when the deployment job reports success.

## 5. Prove the new release is live

Wait for the watcher to report verified rollout. Restart Terminal A if needed, then run these from Terminal C:

```bash
bash scripts/verify-release.sh "$LOCAL_URL" "$VERSION" "$MERGE_SHA"
bash scripts/verify-release.sh "$PUBLIC_URL" "$VERSION" "$MERGE_SHA"
kubectl --kubeconfig "$HOME/.pongo-assessment/admin.yaml" -n pongo get deploy,pods -o wide
```

Refresh the signed-in homepage through Cloudflare. Show **Service Health Overview** on the page and tab, the new version and SHA at `/version`, and the Kubernetes image digest matching GitHub’s publish job. [Pipeline and recovery details](docs/foemi-deployment.md#troubleshoot-and-collect-evidence)
