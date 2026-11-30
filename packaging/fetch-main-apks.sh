#!/usr/bin/env bash
set -euo pipefail

# Resolve annotated and lightweight tags to the commit actually checked out.
commit=$(git rev-parse HEAD)
test "$(git rev-parse "${GITHUB_SHA}^{commit}")" = "$commit"
run_id=$(gh run list --workflow packages.yml --branch main --event workflow_dispatch --commit "$commit" \
  --status success --limit 1 --json databaseId --jq '.[0].databaseId // empty')
if [[ ! "$run_id" =~ ^[0-9]+$ ]]; then
  echo "::error::No successful manual run of packages.yml on main for $commit."
  exit 1
fi

# Bind the selected artifacts to this repository, entry workflow, branch and
# exact commit. In particular, a fork or another workflow cannot supply inputs.
gh api "repos/$GH_REPO/actions/runs/$run_id" | jq -e --arg repo "$GH_REPO" --arg commit "$commit" '
  .repository.full_name == $repo and .head_repository.full_name == $repo and
  .path == ".github/workflows/packages.yml" and .event == "workflow_dispatch" and
  .head_branch == "main" and .head_sha == $commit and
  .status == "completed" and .conclusion == "success"
' >/dev/null
echo "Verifying against main Actions run $run_id at $commit"

for abi in armeabi-v7a arm64-v8a x86_64; do
  reference="$RUNNER_TEMP/main-apks/$abi"
  mkdir -p "$reference"
  gh run download "$run_id" --name "installer-android-$abi" --dir "$reference"
  expected="$reference/record-everything-${VERSION}-android-${abi}.apk"
  test -f "$expected"
  test ! -L "$expected"
  test "$(find "$reference" -mindepth 1 | wc -l)" -eq 1
done
