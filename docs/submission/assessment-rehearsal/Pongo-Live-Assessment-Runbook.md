# Pongo live assessment runbook

Use slide 12 to switch to the live demo. Show the signed-in homepage at `/`, then change its **Overview** heading and browser-tab title to **Service Health Overview** while the lecturer is watching. Follow the GitHub Actions run to a verified rollout. Finish by refreshing the signed-in homepage and showing `/version` through the same Cloudflare hostname.

**Starting point verified on 2 December 2026.** The Mac’s `pongo-foemi-local` cluster was running with two ready web replicas, one ready scheduler replica, and PostgreSQL. The web app returned `v1.2.0`, commit `7e6e091`. GHCR listed three assessment versions through `v1.2.0`. Recheck the running version and the next tag before presenting.

## 1. What is running where?

```text
Delivery: GitHub PR → Actions tests + Docker build + Trivy → GHCR image digest
          → GitHub deployment request → watcher on my Mac → K3s rollout

Traffic:  Lecturer’s browser → Cloudflare HTTPS → cloudflared on my Mac
          → localhost:18114 → kubectl port-forward → pongo-web → Next.js Pod

Data:     Bun scheduler → checks websites and APIs → writes PostgreSQL history
          Next.js → reads PostgreSQL → shows the status page and APIs
```

**What to say.** “Docker Desktop runs the local K3s cluster on my Mac. Kubernetes runs Pongo’s web app, scheduler, and PostgreSQL. Cloudflare Quick Tunnel gives that running Kubernetes app a temporary public HTTPS address. GitHub Actions builds and publishes the release, and a watcher on my Mac picks up the deployment request and reports the verified rollout.” Cloudflare Pages is a separate hosting product. The tunnel gives this demo a public entry point while the compute and data stay on the Mac. [Quick Tunnels](https://developers.cloudflare.com/tunnel/get-started/quick-tunnels/) · [Cloudflare Pages](https://developers.cloudflare.com/pages/)

The earlier nine-endpoint showcase was a separate local instance with controlled test responses. Open the **K3s** dashboard and tunnel it from port `18114` to prove that the hosted pipeline changed the release. This dashboard monitors Vercel, Hacker News, and Wikipedia.

## 2. Before the assessment: start the local Kubernetes app

Start Docker Desktop. In a private setup terminal, check the existing cluster containers. If they are stopped, start the same containers so you keep the existing cluster and database.

```bash
cd ~/Documents/GitHub/pongo-monitoring
docker info --format '{{.ServerVersion}}'
docker ps -a --filter name=k3d-pongo-foemi-local
gh auth status
```

Run the following only if the cluster is stopped. If the containers are missing, use the [cluster setup instructions](../../foemi-deployment.md#create-and-configure-a-local-cluster).

```bash
docker start k3d-pongo-foemi-local-server-0 k3d-pongo-foemi-local-serverlb
```

Prepare the admin kubeconfig using the API port from Docker. It mapped to `18328` when checked. Then prepare the watcher’s scoped kubeconfig using the existing `pongo-deployer` ServiceAccount. Run this before screen sharing. The kubeconfigs contain credentials.

```bash
umask 077
mkdir -p "$HOME/.pongo-assessment"
chmod 700 "$HOME/.pongo-assessment"
ADMIN="$HOME/.pongo-assessment/admin.yaml"
WATCHER="$HOME/.pongo-assessment/watcher.yaml"
API_PORT=$(docker port k3d-pongo-foemi-local-serverlb 6443/tcp |
  sed -n 's/^127\.0\.0\.1://p')

# If API_PORT is empty, inspect the Docker mapping before continuing.
docker exec k3d-pongo-foemi-local-server-0 cat /etc/rancher/k3s/k3s.yaml |
  sed "s@127.0.0.1:6443@127.0.0.1:$API_PORT@" > "$ADMIN"
chmod 600 "$ADMIN"
kubectl --kubeconfig "$ADMIN" -n pongo get deploy,sts,pods

CA_FILE=$(mktemp)
kubectl --kubeconfig "$ADMIN" config view --raw --minify \
  -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' |
  openssl base64 -d -A > "$CA_FILE"
kubectl --kubeconfig "$WATCHER" config set-cluster pongo-local \
  --server="https://127.0.0.1:$API_PORT" --certificate-authority="$CA_FILE" --embed-certs
kubectl --kubeconfig "$WATCHER" config set-credentials pongo-deployer \
  --token="$(kubectl --kubeconfig "$ADMIN" -n pongo create token pongo-deployer --duration=8h)"
kubectl --kubeconfig "$WATCHER" config set-context pongo-local \
  --cluster=pongo-local --user=pongo-deployer --namespace=pongo
kubectl --kubeconfig "$WATCHER" config use-context pongo-local
chmod 600 "$WATCHER"
rm -f "$CA_FILE"
kubectl --kubeconfig "$WATCHER" -n pongo auth can-i patch deployments.apps
```

**Terminal A · Deployment watcher.** Start this before the merge and leave it running. The GitHub login needs Actions read and Deployments write access. The terminal prints the log directory and the result of each deployment request.

```bash
cd ~/Documents/GitHub/pongo-monitoring
KUBECONFIG="$HOME/.pongo-assessment/watcher.yaml" bash scripts/watch-local-deployments.sh
```

**Terminal B · Local web access.** This exposes the already running app on your Mac. Kubernetes starts the Next.js web process from the deployed image.

```bash
kubectl --kubeconfig "$HOME/.pongo-assessment/admin.yaml" -n pongo \
  port-forward --address 127.0.0.1 svc/pongo-web 18114:80
```

**Terminal C · Baseline and demo commands.** Check the current release first. Use `bun run dev` for a separate source preview only. If the lecturer asks how to start that preview, use the [README’s local setup](../../../README.md#quick-start), which uses SQLite by default and starts the scheduler separately.

```bash
cd ~/Documents/GitHub/pongo-monitoring
LOCAL_URL=http://127.0.0.1:18114
curl -fsS "$LOCAL_URL/health"; printf '\n'
curl -fsS "$LOCAL_URL/ready"; printf '\n'
curl -fsS "$LOCAL_URL/version" | jq
curl -fsS "$LOCAL_URL/shared/status/status.json" | jq '.page | {name, url}'
open "$LOCAL_URL/shared/status"
```

Expect `/health` to return `{"status":"ok"}` and `/ready` to return `{"status":"ready"}`. If the database check fails, `/ready` returns HTTP `503` and `{"status":"unavailable"}`. Kubernetes excludes unready web Pods from Service traffic. Dashboard monitor colors describe the websites being checked. They can be red even when Pongo itself is ready.

## 3. Before the assessment: get the public Cloudflare URL

**Terminal D · Quick Tunnel.** Keep the Mac awake, and keep the port-forward and tunnel terminals open. Keep the dashboard access code configured and share the public status path.

```bash
cloudflared tunnel --url http://127.0.0.1:18114
```

Copy the `https://…trycloudflare.com` hostname printed by `cloudflared`. In **Terminal C**, paste the hostname in `PUBLIC_URL` without the path or trailing slash. Check the URL in a browser, ideally on a separate network as well. The public `/version` should match the local `/version`.

```bash
PUBLIC_URL='https://PASTE-YOUR-ACTUAL-HOSTNAME.trycloudflare.com'
curl -fsS "$PUBLIC_URL/version" | jq
open "$PUBLIC_URL/shared/status"
open "$PUBLIC_URL/login"
```

Sign in at `/login` with the app access code before sharing your screen. Open `/` in that signed-in window and show the **Overview** heading and tab title. Visitors without a session see the public status page. Share `/shared/status` with the lecturer for anonymous viewing and demonstrate the homepage in your signed-in browser.

For the **new demo release**, set the repository’s `PONGO_PUBLIC_URL` to that HTTPS origin before opening or merging the release PR. This makes the fresh build emit public canonical links in the status APIs. The current build’s `page.url` was pointing at `http://127.0.0.1:18332`. A browser can still visit the public dashboard directly by its tunnel URL before the new release. Preserve the old variable value if you need it for future builds.

```bash
gh variable get PONGO_PUBLIC_URL -R gitongatonny/pongo-monitoring
gh variable set PONGO_PUBLIC_URL -R gitongatonny/pongo-monitoring --body "$PUBLIC_URL"
```

If the port-forward ends while a web Pod is replaced, wait for a ready Pod and rerun **Terminal B** on port `18114`. Keep **Terminal D** open to retain the same public hostname. Starting a new Quick Tunnel produces a new hostname. Quick Tunnels have no guaranteed 24-hour uptime. A named Cloudflare Tunnel with DNS for your own subdomain is the option for a stable address. [Cloudflare Tunnel setup](https://developers.cloudflare.com/tunnel/get-started/)

## 4. During the assessment: make the change and release it

In **Terminal C**, begin from current `origin/main`. The commands use a separate Git worktree so the assessment materials in your current checkout stay available. If `v1.2.1` resolves in GHCR, choose the next unused patch version and use it consistently below. An auth or network error leaves availability unknown.

```bash
DEMO_VERSION=v1.2.1
DEMO_BRANCH=demo/live-homepage-title-$DEMO_VERSION
docker buildx imagetools inspect "ghcr.io/gitongatonny/pongo-monitoring:$DEMO_VERSION"
git fetch origin main
DEMO_DIR=$(mktemp -d /tmp/pongo-live-assessment.XXXXXX)
git worktree add -b "$DEMO_BRANCH" "$DEMO_DIR" origin/main
cd "$DEMO_DIR"
open -e src/app/page.tsx release.json
```

Edit these **two files** while the lecturer watches, then save both.

| File | Change |
| --- | --- |
| [`src/app/page.tsx`](../../../src/app/page.tsx) | In `metadata`, change `title: "Overview"` to `title: "Service Health Overview"`. In `<PageHeading>`, change `title="Overview"` to `title="Service Health Overview"`. The root layout appends the site name and tagline to the tab title. |
| [`release.json`](../../../release.json) | Set `"version": "v1.2.1"` or the unused version you chose. CI checks for a version change on the merge to `main`. |

```bash
git diff --check
git diff -- src/app/page.tsx release.json
git add src/app/page.tsx release.json
git commit -m "feat: rename the Pongo homepage heading and title"
git push -u origin "$DEMO_BRANCH"
gh pr create --base main --head "$DEMO_BRANCH" \
  --title "Rename the Pongo homepage heading and title" \
  --body "Update the homepage heading and browser-tab title. Bump the release to $DEMO_VERSION."
PR_NUMBER=$(gh pr view "$DEMO_BRANCH" --json number --jq .number)
gh pr checks "$PR_NUMBER" --watch
```

Open the PR **Checks** tab and point to quality and unit tests, browser tests, and Docker image build and scan. After the required checks pass and any required approval is in place, merge the PR. This starts a separate **push** run on `main`. Allow time for both runs. The historical `v1.2.0` main run took about 12 minutes.

```bash
gh pr merge "$PR_NUMBER" --merge
MERGE_SHA=$(gh pr view "$PR_NUMBER" --json mergeCommit --jq .mergeCommit.oid)
gh run list --workflow ci.yml --branch main --event push --commit "$MERGE_SHA"
RUN_ID=$(gh run list --workflow ci.yml --branch main --event push --commit "$MERGE_SHA" \
  --limit 1 --json databaseId --jq '.[0].databaseId // empty')
# If RUN_ID is empty, repeat the assignment after the run appears.
if [ -n "$RUN_ID" ]; then gh run view "$RUN_ID" --web; fi
```

Follow the run in the browser, or use `gh run watch "$RUN_ID" --exit-status` once the ID is available. Show **Publish scanned image** for the GHCR tag and digest. Then show **Request and verify local K3s deployment** and Terminal A. The watcher applies the reviewed manifests. It runs a migration Job, waits for web and scheduler rollout, and checks the app before reporting success in GitHub. While the run proceeds, you can show the recorded failed browser test and its correction. If deployment is still running at the end, report it as pending and show the run URL.

## 5. After the run: prove the public URL serves the new release

Restart Terminal B on the same port if necessary. In **Terminal C**:

```bash
ADMIN="$HOME/.pongo-assessment/admin.yaml"
bash scripts/verify-release.sh "$LOCAL_URL" "$DEMO_VERSION" "$MERGE_SHA"
kubectl --kubeconfig "$ADMIN" -n pongo rollout status deploy/pongo-web
kubectl --kubeconfig "$ADMIN" -n pongo rollout status deploy/pongo-scheduler
kubectl --kubeconfig "$ADMIN" -n pongo get deploy,pods -o wide
curl -fsS "$PUBLIC_URL/version" | jq
curl -fsS "$PUBLIC_URL/shared/status/status.json" | jq '.page | {name, url}'
curl -fsS "$PUBLIC_URL/api/status.json" | jq '.page.url'
open "$PUBLIC_URL/shared/status"
open "$PUBLIC_URL/"
```

On the signed-in homepage, show **Service Health Overview** as the main heading and the start of the browser-tab title. Show the fresh version and full merge SHA from public `/version` and the image digest from `kubectl` matching the publish job. Save the PR URL, main run URL, tag and digest, rollout status, and public version output. Keep a local baseline screenshot and the successful main-run links handy if the network or tunnel drops. Check Terminal A if GitHub remains queued, and check the Pod events and watcher log if it reports a failed rollout. [Troubleshooting commands](../../foemi-deployment.md#troubleshoot-and-collect-evidence)

## 6. GitHub history: which rows should I show?

**To show just the three published releases**, go to the repo’s **Code → Packages → pongo-monitoring → View all versions**. The `v1.0.0`, `v1.1.0` and `v1.2.0` tags are the assessment releases. Each image also has a `sha-…` tag linking it to its source commit. [Package versions](https://github.com/gitongatonny/pongo-monitoring/pkgs/container/pongo-monitoring/versions)

**Actions** shows workflow runs in time order across multiple branches and events. The `CI #` number identifies a run. In [Actions](https://github.com/gitongatonny/pongo-monitoring/actions), filter **Branch → main** and **Event → push**, then open the runs below. A green `main` run on a docs change can still skip publishing if `release.json` did not change.

| Release | What shipped | Final `main` run | Merge commit | Successful deployment ID |
| --- | --- | --- | --- | --- |
| `v1.0.0` | Initial deployment and operational endpoints | [CI #7, attempt 2](https://github.com/gitongatonny/pongo-monitoring/actions/runs/45139120909/attempts/2) | `6cbbc9a` | `7994702525` |
| `v1.1.0` | Public 24-hour availability summaries | [CI #9](https://github.com/gitongatonny/pongo-monitoring/actions/runs/45145461565) | `92292c0` | `7994949841` |
| `v1.2.0` | Fixed public URLs in the status APIs | [CI #10](https://github.com/gitongatonny/pongo-monitoring/actions/runs/45147300788) | `7e6e091` | `7995192901` |

- **Why `v1.2.0` seems to appear early.** PR #5 was opened and tested before all releases shipped. The red [CI #2](https://github.com/gitongatonny/pongo-monitoring/actions/runs/45136419677) caught a `localhost` URL in a browser test. Build, publish, and deployment were skipped. The corrected PR passed [CI #5](https://github.com/gitongatonny/pongo-monitoring/actions/runs/45136980714), and the eventual `main` merge shipped in CI #10. CI #11 tested the same SHA on `develop`.
- **Why Deployments shows four rows.** In [Deployments](https://github.com/gitongatonny/pongo-monitoring/deployments), filter to `foemi-local`. The two PR #3 rows share commit `6cbbc9a`. The first deployment request `7994026397` failed during CD after publication, and the second request verified the same `v1.0.0` release. The other two green rows are `v1.1.0` and `v1.2.0`. This earlier CD failure is a separate event from the intentional `v1.2.0` PR test failure. [Initial attempt](https://github.com/gitongatonny/pongo-monitoring/actions/runs/45139120909/attempts/1)
- **Why several rows say Active.** The watcher posts deployment statuses with `auto_inactive=false`, so GitHub can retain Active on multiple successful records. To show what is serving traffic now, use `/version` plus the live Deployment’s image digest. [Deployment history](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/view-deployment-history) · [Project release evidence](../../evidence/hosted-releases.md)

## 7. Files to open if the lecturer asks

| File to open | What to point at |
| --- | --- |
| [`.github/workflows/ci.yml`](../../../.github/workflows/ci.yml) | `on` for `main` and `develop`, `needs` for test and scan gates, and the `main` release eligibility step that checks the changed version and merged PR. `publish` pushes the scanned image to GHCR. `deploy` queues the digest for the watcher. |
| [`Dockerfile`](../../../Dockerfile), [`.dockerignore`](../../../.dockerignore), [`docker-entrypoint.js`](../../../docker-entrypoint.js) | The multi-stage build installs dependencies and compiles Next.js. The runtime uses a pinned base image, runs as UID `65532`, and has a Docker `/health` check. `.dockerignore` limits what goes into the build context. The entrypoint launches the web server and handles shutdown signals. |
| [`k8s/web.yaml`](../../../k8s/web.yaml) | The Service selects Pods with `app: pongo-web` and maps port `80` to container port `3000`. The Deployment has two replicas, `RollingUpdate`, `maxUnavailable: 0`, resource requests and limits, and startup, liveness and readiness probes. |
| [`k8s/scheduler.yaml`](../../../k8s/scheduler.yaml), [`src/scheduler/index.ts`](../../../src/scheduler/index.ts) | A separate Bun process schedules monitoring checks. The scheduler uses one replica and `Recreate` to avoid overlapping schedulers during an update. |
| [`k8s/postgres.yaml`](../../../k8s/postgres.yaml), [`k8s/migration-job.yaml`](../../../k8s/migration-job.yaml) | PostgreSQL runs as a StatefulSet and keeps data on a persistent volume claim. The release migration Job upgrades the schema before the app rollout. |
| [`k8s/configmap.yaml`](../../../k8s/configmap.yaml), [`k8s/secret.example.yaml`](../../../k8s/secret.example.yaml), [`k8s/deployer-rbac.yaml`](../../../k8s/deployer-rbac.yaml) | The ConfigMap holds non-secret settings. Open the example Secret to show the expected keys. The scoped Role and ServiceAccount grant the watcher deployment permissions in the `pongo` namespace. |
| [`k8s/kustomization.yaml`](../../../k8s/kustomization.yaml), [`scripts/deploy.sh`](../../../scripts/deploy.sh) | Kustomize assembles the web, scheduler, and ConfigMap resources. The deploy script runs migrations, injects the exact `@sha256` image, applies the manifests, and waits for both rollout statuses. |
| [`scripts/watch-local-deployments.sh`](../../../scripts/watch-local-deployments.sh), [`scripts/verify-release.sh`](../../../scripts/verify-release.sh) | The Mac polls GitHub over an outbound connection, checks the request’s run and SHA against `main`, fetches that commit’s manifests, then reports the verified result. The verifier checks health, readiness, exact version and SHA, and the status API response. |
| [`/health` route](../../../src/app/health/route.ts), [`/ready` route](../../../src/app/ready/route.ts), [`/version` route](../../../src/app/version/route.ts) | `/health` confirms the web process answers. `/ready` queries the monitoring results table, with a one-second deadline. `/version` reports the release from `release.json` and the image’s build commit. A failing readiness probe removes a Pod from regular Service traffic. A failing liveness probe can cause a restart. |
| [`pongo/dashboards/status.ts`](../../../pongo/dashboards/status.ts), [`pongo/monitors/`](../../../pongo/monitors/) | The dashboard file names the public page and selects monitors by ID. The monitor files define the endpoints and how Pongo interprets their responses. |
