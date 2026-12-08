#!/usr/bin/env bash
# Look up the size summary a previous run recorded for the base, so the base
# does not have to be built again.
#
#   find_base_size.sh <repo> <ref> <tag> <artifact name> <asset name> <out file>
#
# <repo>  owner/name.
# <ref>   the base commit (a sha, or a ref the API resolves to one).
# <tag>   the base release tag, or "" if the base is not a release.
#
# Tries, in order:
#   1. the release asset <asset name> on release <tag> (kept for good);
#   2. the newest unexpired artifact <artifact name> uploaded by a run of this
#      repository (not a fork) whose head commit is the base commit.
#
# Writes the summary to <out file> and prints "source=<where it came from>"
# for $GITHUB_OUTPUT on success. Exits 1 (and writes nothing) when nothing
# valid was found; the caller then builds the base. Needs GH_TOKEN, with
# actions: read for artifacts.
set -uo pipefail

repo=$1 ref=$2 tag=$3 artifact=$4 asset=$5 out=$6
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Writes $1 to $out if it is a valid summary.
accept() {
  python3 "$here/idf_size_report.py" --normalize --in-file "$1" --out-file "$out"
}

if [ -n "$tag" ]; then
  if gh release download "$tag" -R "$repo" -p "$asset" -D "$work/release" 2>/dev/null &&
     accept "$work/release/$asset"; then
    echo "Found $asset on release $tag" >&2
    echo "source=release $tag"
    exit 0
  fi
  echo "No usable $asset on release $tag" >&2
fi

sha=$ref
if ! [[ $sha =~ ^[0-9a-f]{40}$ ]]; then
  sha=$(gh api "repos/$repo/commits/$ref" -q .sha 2>/dev/null) || sha=
fi
repo_id=$(gh api "repos/$repo" -q .id 2>/dev/null) || repo_id=
if [ -z "$sha" ] || [ -z "$repo_id" ]; then
  echo "Could not resolve $ref or $repo through the API" >&2
  exit 1
fi

# Newest first. Only runs of this repository: a fork's pull request run can
# upload an artifact with the same name.
ids=$(gh api --paginate "repos/$repo/actions/artifacts?name=$artifact&per_page=100" \
  -q ".artifacts[] | select(.expired == false
        and .workflow_run.head_sha == \"$sha\"
        and .workflow_run.head_repository_id == $repo_id) | .id" 2>/dev/null) || {
  echo "Could not list artifacts (does the workflow grant actions: read?)" >&2
  exit 1
}
for id in $ids; do
  if gh api "repos/$repo/actions/artifacts/$id/zip" > "$work/a.zip" 2>/dev/null &&
     unzip -o -q "$work/a.zip" size.json -d "$work/$id" 2>/dev/null &&
     accept "$work/$id/size.json"; then
    echo "Found artifact $artifact ($id) for ${sha:0:7}" >&2
    echo "source=artifact ${sha}"
    exit 0
  fi
done
echo "No recorded $artifact for ${sha:0:7}" >&2
exit 1
