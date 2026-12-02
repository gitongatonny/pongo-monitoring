#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
repo=gitongatonny/pongo-monitoring
session="$HOME/.pongo-assessment/live-session"
local_url=http://127.0.0.1:18114
local_only=false
if [[ "${1:-}" == --local ]]; then local_only=true; shift; fi
mode=${1:---preview}
pr=
case "$mode" in
  --preview|--deploy) version=${2:-v1.2.1}; [[ $# -le 2 ]] ;;
  --merge) pr=${2:-}; version=${3:-v1.2.1}; [[ "$pr" =~ ^[0-9]+$ && $# -le 3 ]] ;;
  *) echo "Usage: $0 [--local] [--preview|--deploy] [vX.Y.Z] or $0 [--local] --merge PR_NUMBER [vX.Y.Z]" >&2; exit 2 ;;
esac
if [[ ! "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo 'Provide a release version such as v1.2.1.' >&2
  exit 2
fi

origin=$(git remote get-url origin)
case "$origin" in
  "https://github.com/$repo"|"https://github.com/$repo.git"|"git@github.com:$repo"|"git@github.com:$repo.git") ;;
  *) echo "This Mac demo uses $repo as origin." >&2; exit 1 ;;
esac

public_url=
if [[ "$mode" != --preview ]]; then
  if [[ ! -s "$session/pid" ]] || ! kill -0 "$(cat "$session/pid")" 2>/dev/null; then
    echo 'Start scripts/start-mac-demo.sh in another terminal and wait for the Cloudflare URL.' >&2
    exit 1
  fi
  if $local_only; then
    echo "Local demo: verifying through $local_url."
    curl -fsS --max-time 10 "$local_url/version" | jq -e '.version and .commit'
  else
    if [[ ! -s "$session/public-url" ]]; then
      echo 'No verified Cloudflare URL yet. Check the starter or use --local before --deploy for a local demo.' >&2
      exit 1
    fi
    public_url=$(cat "$session/public-url")
    [[ "$public_url" =~ ^https://[a-z0-9-]+\.trycloudflare\.com$ ]]
    if [[ -s "$session/cloudflare-ip" ]]; then
      cf_host=${public_url#https://}
      cf_ip=$(cat "$session/cloudflare-ip")
      export cf_host cf_ip
      curl() { command curl --resolve "$cf_host:443:$cf_ip" "$@"; }
      export -f curl
    fi
    echo "Checking the running demo at $public_url."
    curl -fsS --max-time 10 "$public_url/version" | jq -e '.version and .commit'
  fi
  gh auth status
fi

release_worktree=
if [[ "$mode" != --merge ]]; then
  git fetch origin main
  current_version=$(git show origin/main:release.json | jq -er .version)
  if [[ "$current_version" == "$version" ]]; then
    echo "main already uses $version. Choose an unused version." >&2
    exit 1
  fi
  if [[ "$mode" == --deploy ]]; then
    if tag_result=$(docker buildx imagetools inspect "ghcr.io/$repo:$version" 2>&1); then
      echo "Image tag $version already exists. Choose an unused version." >&2
      exit 1
    fi
    if ! grep -qiE 'manifest unknown|not found' <<< "$tag_result"; then
      printf '%s\n' "$tag_result" >&2
      exit 1
    fi
  fi
  release_worktree=$(mktemp -d /tmp/pongo-live-release.XXXXXX)
  branch="demo/homepage-$version"
  if [[ "$mode" == --preview ]]; then
    git worktree add --detach "$release_worktree" origin/main
    trap 'git -C "$root" worktree remove --force "$release_worktree"' EXIT
  else
    git worktree add -b "$branch" "$release_worktree" origin/main
    printf 'Release worktree: %s\n' "$release_worktree"
  fi
  cd "$release_worktree"
  python3 - "$version" <<'PY'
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
  git --no-pager diff -- src/app/page.tsx release.json
  if [[ "$mode" == --preview ]]; then
    echo 'Preview complete. Use --deploy when ready to open and merge the release PR.'
    exit 0
  fi
  bun install --frozen-lockfile --ignore-scripts
  git add src/app/page.tsx release.json
  CI=true git commit -m 'feat: rename the Pongo homepage heading and title'
  git push -u origin "$branch"
  pr_url=$(gh pr create -R "$repo" --base main --head "$branch" --fill)
  echo "$pr_url"
  pr=${pr_url##*/}
  [[ "$pr" =~ ^[0-9]+$ ]]
fi

pr_data=$(gh pr view "$pr" -R "$repo" --json baseRefName,headRefName,headRefOid,headRepositoryOwner,state,files,isDraft)
if ! jq -e --arg owner "${repo%%/*}" '.baseRefName == "main" and .headRepositoryOwner.login == $owner and
  (.state == "OPEN" or .state == "MERGED") and (.isDraft | not) and
  ([.files[].path] | sort) == ["release.json","src/app/page.tsx"]' <<< "$pr_data" >/dev/null; then
  echo 'Select an assessment release PR into main that changes only the homepage and release.json.' >&2
  exit 1
fi
head_sha=$(jq -er .headRefOid <<< "$pr_data")
pr_version=$(gh api "repos/$repo/contents/release.json?ref=$head_sha" \
  -H 'Accept: application/vnd.github.raw+json' | jq -er .version)
if [[ "$pr_version" != "$version" ]]; then
  echo "PR #$pr uses $pr_version. Pass that exact version to this script." >&2
  exit 1
fi

wait_for_run() {
  local sha=$1 event=$2 branch=$3 id attempt
  for attempt in {1..30}; do
    id=$(gh run list -R "$repo" --workflow ci.yml --event "$event" --commit "$sha" --branch "$branch" \
      --limit 1 --json databaseId --jq '.[0].databaseId // empty') || return 1
    if [[ -n "$id" ]]; then printf '%s\n' "$id"; return; fi
    sleep 3
  done
  echo "GitHub has not listed the $event run for $sha yet." >&2
  return 1
}

if [[ "$(jq -r .state <<< "$pr_data")" == OPEN ]]; then
  echo "Waiting for the validation run for PR #$pr."
  pr_run=$(wait_for_run "$head_sha" pull_request "$(jq -er .headRefName <<< "$pr_data")")
  echo "PR checks: https://github.com/$repo/actions/runs/$pr_run"
  gh run watch "$pr_run" -R "$repo" --exit-status
  gh pr checks "$pr" -R "$repo" --watch --fail-fast
  if [[ -n "$public_url" ]]; then gh variable set PONGO_PUBLIC_URL -R "$repo" --body "$public_url"; fi
  echo "Merging PR #$pr. Keep the starter terminal open."
  gh pr merge "$pr" -R "$repo" --merge --match-head-commit "$head_sha"
fi

merge_sha=$(gh pr view "$pr" -R "$repo" --json mergeCommit --jq '.mergeCommit.oid // empty')
if [[ -z "$merge_sha" ]]; then
  echo "GitHub has not merged PR #$pr yet. When it merges, resume with --merge $pr $version." >&2
  exit 1
fi
echo "Waiting for the main release run for $merge_sha."
release_run=$(wait_for_run "$merge_sha" push main)
echo "Release workflow: https://github.com/$repo/actions/runs/$release_run"
gh run watch "$release_run" -R "$repo" --exit-status
if ! gh run view "$release_run" -R "$repo" --json jobs |
  jq -e '.jobs | any(.name == "Request and verify local K3s deployment" and .conclusion == "success")' >/dev/null; then
  echo 'The workflow finished without a verified deployment. Check the release workflow above.' >&2
  exit 1
fi

for attempt in {1..15}; do
  if curl -fsS --max-time 3 "$local_url/version" 2>/dev/null |
    jq -e --arg sha "$merge_sha" '.commit == $sha' >/dev/null; then break; fi
  sleep 2
done
echo 'Verifying the release on the Mac.'
bash "$root/scripts/verify-release.sh" "$local_url" "$version" "$merge_sha"
if [[ -n "$public_url" ]]; then
  echo 'Verifying the release through Cloudflare.'
  bash "$root/scripts/verify-release.sh" "$public_url" "$version" "$merge_sha"
fi
kubectl --kubeconfig "$session/admin.yaml" -n pongo get deploy/pongo-web deploy/pongo-scheduler \
  -o 'custom-columns=NAME:.metadata.name,READY:.status.readyReplicas,IMAGE:.spec.template.spec.containers[0].image'
echo "Verified $version. Refresh the signed-in homepage at ${public_url:-$local_url}/."
