# FOEMI live assessment commands

Use this copyable companion with the practice PDF. The merge command runs the real delivery pipeline. Use it during the live assessment.

## Prepare the Mac and credentials
Use three terminals. Terminal A runs the watcher, B forwards the web Service, and C is for Git and verification. Run the setup below from the repository root in an interactive Bash shell. Docker Desktop and K3s must be up. The 18328 API port is the value observed on this Mac. Read the actual mapping if it differs.

```bash
cd ~/Documents/GitHub/pongo-monitoring
gh auth status
docker port k3d-pongo-foemi-local-serverlb 6443/tcp
mkdir -p "$HOME/.pongo-assessment"
chmod 700 "$HOME/.pongo-assessment"
umask 077
export ADMIN="$HOME/.pongo-assessment/admin.yaml"
export WATCHER="$HOME/.pongo-assessment/watcher.yaml"
docker exec k3d-pongo-foemi-local-server-0 \
  cat /etc/rancher/k3s/k3s.yaml | \
  sed 's@127.0.0.1:6443@127.0.0.1:18328@' > "$ADMIN"
kubectl --kubeconfig "$ADMIN" -n pongo get deploy,sts
kubectl --kubeconfig "$ADMIN" -n pongo \
  get serviceaccount pongo-deployer
```

## Create the scoped watcher kubeconfig
The admin file stays on the Mac. The watcher uses a temporary token for the existing pongo-deployer service account. Run this shortly before presenting. GitHub CLI credentials need Actions read and Deployments write.

```bash
api=$(kubectl --kubeconfig "$ADMIN" config view --minify \
  -o jsonpath='{.clusters[0].cluster.server}')
ca=$(mktemp)
kubectl --kubeconfig "$ADMIN" config view --raw --minify \
  -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' \
  | openssl base64 -d -A > "$ca"
kubectl --kubeconfig "$WATCHER" config set-cluster pongo-local \
  --server="$api" --certificate-authority="$ca" --embed-certs
kubectl --kubeconfig "$WATCHER" config set-credentials pongo-deployer \
  --token="$(kubectl --kubeconfig "$ADMIN" -n pongo \
  create token pongo-deployer --duration=8h)"
kubectl --kubeconfig "$WATCHER" config set-context pongo-local \
  --cluster=pongo-local --user=pongo-deployer --namespace=pongo
kubectl --kubeconfig "$WATCHER" config use-context pongo-local
rm -f "$ca"
```


## Start the watcher and show baseline
## Terminal A · Watcher
Run from the Pongo repository, then leave it open. It polls GitHub for an eligible deployment and applies the verified digest. The GitHub Actions deployment job waits for its result.

```bash
cd ~/Documents/GitHub/pongo-monitoring
KUBECONFIG="$HOME/.pongo-assessment/watcher.yaml" \
  bash scripts/watch-local-deployments.sh
```

## Terminal B · Web Service
This uses port 18114 to avoid conflicting with the temporary demo and rehearsal forwarding. Restart this command if the selected web Pod is replaced during rollout.

```bash
kubectl --kubeconfig "$HOME/.pongo-assessment/admin.yaml" \
  -n pongo port-forward --address 127.0.0.1 svc/pongo-web 18114:80
```

## Terminal C · Before the change

```bash
cd ~/Documents/GitHub/pongo-monitoring
export BASE=http://127.0.0.1:18114
curl -fsS "$BASE/health"
curl -fsS "$BASE/ready"
curl -fsS "$BASE/version" | jq
curl -fsS "$BASE/shared/status/status.json" | jq -r '.page.name'
open "$BASE/shared/status"
```


## Make the presentation change
Use a fresh branch from current origin/main. The two-file change makes the result visible and triggers the release gate. Keep the public dashboard slug as status. Use an unused GHCR tag. The original project baseline can use v1.2.1 if the tag is still available.

```bash
export DEMO_VERSION=v1.2.1
export DEMO_BRANCH=demo/foemi-live-release
git fetch origin main
git switch -c "$DEMO_BRANCH" origin/main
docker buildx imagetools inspect \
  "ghcr.io/gitongatonny/pongo-monitoring:$DEMO_VERSION"
```

If the tag resolves, choose a different unused version and update DEMO_VERSION. An authentication or network error means tag availability is still unknown.

```bash
python3 - "$DEMO_VERSION" <<'PY'
from pathlib import Path
import json
import sys
dashboard = Path("pongo/dashboards/status.ts")
source = dashboard.read_text()
old = 'name: "Status"'
assert source.count(old) == 1, "Check the current dashboard name."
dashboard.write_text(source.replace(old, 'name: "Service Status"', 1))
release = Path("release.json")
data = json.loads(release.read_text())
assert data["version"] != sys.argv[1]
data["version"] = sys.argv[1]
release.write_text(json.dumps(data, indent=2) + "\n")
PY
git diff --check
git diff -- pongo/dashboards/status.ts release.json
git add pongo/dashboards/status.ts release.json
git commit -m "feat: update public dashboard title"
git push -u origin "$DEMO_BRANCH"
gh pr create --base main --head "$DEMO_BRANCH" \
  --title "Update the public status dashboard title" \
  --body "Change the visible dashboard title and bump the release version."
```


## Run GitHub CI and release
Opening the PR initiates validation. A normal merge commit into main initiates release eligibility. GitHub runs quality and browser tests before the ARM64 image build and Trivy scan. Main builds the reviewed merge commit, publishes the scanned image, and queues deployment by digest.

```bash
pr_number=$(gh pr view "$DEMO_BRANCH" --json number --jq '.number')
gh pr checks "$pr_number" --watch
gh pr merge "$pr_number" --merge
merge_sha=$(gh pr view "$pr_number" --json mergeCommit \
  --jq '.mergeCommit.oid')
gh run list --branch main --commit "$merge_sha" --event push
run_id=$(gh run list --branch main --commit "$merge_sha" --event push \
  --limit 1 --json databaseId --jq '.[0].databaseId // empty')
test -n "$run_id" && gh run watch "$run_id" --exit-status
gh run view "$run_id" --web
```

If the run has not appeared yet, rerun the run_id assignment after GitHub starts it. Open the publish job summary and record the digest. If the hosted build cannot fetch a font, fix the build through the PR and rerun the gates before merging. Open the deploy job and point to rollout verification. If the watcher is inactive, the deployment stays queued until the wait expires.

## Verify rollout and running image
Return to Terminal C. If the port-forward closed, restart Terminal B before verifying. The script checks health, readiness, the expected version and full merge SHA, and a business status response.

```bash
export ADMIN="$HOME/.pongo-assessment/admin.yaml"
bash scripts/verify-release.sh "$BASE" "$DEMO_VERSION" "$merge_sha"
curl -fsS "$BASE/shared/status/status.json" | jq -r '.page.name'
kubectl --kubeconfig "$ADMIN" -n pongo rollout status deploy/pongo-web
kubectl --kubeconfig "$ADMIN" -n pongo rollout status deploy/pongo-scheduler
kubectl --kubeconfig "$ADMIN" -n pongo get deploy
kubectl --kubeconfig "$ADMIN" -n pongo get pods -l app=pongo-web \
  -o 'custom-columns=NAME:.metadata.name,IMAGE:.spec.containers[0].image,IMAGE_ID:.status.containerStatuses[0].imageID'
open "$BASE/shared/status"
```

## What to show
Point to the new title. Match the runtime commit to the main workflow commit. Compare the Pod image and its runtime image ID with the publish job's digest. Readiness plus a matching version and image gives evidence of a working rollout.

## Rehearse the failure and recovery story
Show the red v1.2.0 draft run. The browser test expected https://status.example.test and received localhost. The failed test blocked image build, publish and deploy. Open the passing correction, then the main release and its verified rollout.
## Troubleshooting commands

```bash
gh run view "$run_id" --log-failed
kubectl --kubeconfig "$ADMIN" -n pongo get jobs,pods
kubectl --kubeconfig "$ADMIN" -n pongo get events \
  --sort-by=.lastTimestamp
kubectl --kubeconfig "$ADMIN" -n pongo logs deploy/pongo-web --tail=80
curl -fsS "$BASE/version" | jq
```

If CD stalls, verify the registry digest, watcher terminal, token expiry, migration Job and Pod readiness. Keep the last known release evidence available while a new hosted run is still executing. For a live rollback, only restore a compatible application revision after reviewing any database schema change.
