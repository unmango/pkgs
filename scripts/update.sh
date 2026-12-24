#!/usr/bin/env bash
# package-updates.yml reads --bump's last stdout line as the PR title, and exit 3 as a failed build.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Packages nix-update can't drive end to end.
# Quoted keys: shfmt reads a bare hyphenated index as arithmetic and would
# rewrite [aspire-cli] to [aspire - cli].
declare -A manual_only=(
  ["aspire-cli"]="nix-update's fetch-deps run fails to load the dotnet command"
  ["claude-desktop"]="two per-arch .deb hashes that move together, read from an apt pool index rather than a git host"
  ["coderabbit"]="four per-platform zip hashes that move together, and no git host to read a version from"
  ["jdtls-mcp"]="three per-platform tarball hashes that move together"
  ["salesforce-cli"]="npm tarball src rewritten by a runCommand nix-update cannot see through"
  ["unifi-os-server"]="two per-arch installer URLs that each embed a build id, and no index to read a version from"
  ["unified"]="a package set, not a package: each upstream repo carries a vendored lockfile and, for monorepos, a workspaces.json from workspaces.sh"
)

# Packages whose src host nix-update reads no versions from.
declare -A version_url=(
  ["context-mapper-cli"]="https://github.com/ContextMapper/context-mapper-cli"
)

pin() { sed -n 's/^[[:space:]]*'"$1"' = "\(.*\)";/\1/p' "$2" | head -n1; }

list() {
  local dir name version
  for dir in pkgs/*/; do
    dir=${dir%/}
    name=$(basename "$dir")
    [[ -f $dir/default.nix ]] || continue
    # Packages blocked on an upstream fix are left out of pkgs/default.nix.
    grep -q "callPackage \./$name " pkgs/default.nix || continue

    if [[ -n ${manual_only[$name]:-} ]]; then
      echo "$name: needs a manual bump: ${manual_only[$name]}" >&2
      continue
    fi
    version=$(pin version "$dir/default.nix")
    # An unstable pin tracks a commit on a source with no usable releases.
    if [[ -z $version || $version == *unstable-* ]]; then
      echo "$name: skipped, no release version pinned (${version:-none})" >&2
      continue
    fi
    echo "$name"
  done
}

# Prints the pinned rev's release date, or nothing for a non-GitHub source.
released() {
  local src owner repo rev at
  src=$(nix eval --json ".#$1.src" --apply 's: { owner = s.owner or ""; repo = s.repo or ""; rev = if s.tag or null != null then s.tag else s.rev or ""; }') || return 0
  owner=$(jq -r .owner <<<"$src")
  repo=$(jq -r .repo <<<"$src")
  rev=$(jq -r .rev <<<"$src")
  [[ -n $owner && -n $repo && -n $rev ]] || return 0
  # gh prints the error body to stdout. Only a 404 falls back to the commit date.
  if at=$(gh api "repos/$owner/$repo/releases/tags/$rev" --jq .published_at 2>/dev/null); then
    echo "$at"
  elif [[ $at == *'IP allow list'* ]]; then
    # The owner's IP allow list rejects the runner's token but not an anonymous read of a public repo.
    curl -fsS "https://api.github.com/repos/$owner/$repo/releases/tags/$rev" | jq -er .published_at
  elif [[ $at == *'"Not Found"'* ]]; then
    gh api "repos/$owner/$repo/commits/$rev" --jq .commit.committer.date 2>/dev/null || true
  else
    echo "release lookup for $owner/$repo $rev failed: ${at:-no response}" >&2
    return 1
  fi
}

# The newest point release on a Go package's release line (go_1_27 -> 1.27.N).
# nix-update reads no versions from go.dev, and golang/go tags no GitHub releases.
latest_go() {
  local line=${1#go_}
  line=${line/_/\\.}
  curl -fsS https://proxy.golang.org/golang.org/toolchain/@v/list |
    sed -n "s/^v0\.0\.1-go\(${line}\.[0-9]*\)\.linux-amd64$/\1/p" | sort -V | tail -n1
}

bump() {
  local name=$1 dir="pkgs/$1" days=${MIN_RELEASE_AGE_DAYS:-3} old new at nixpkgs
  local -a extra=()
  old=$(pin version "$dir/default.nix")
  [[ -f $dir/package-lock.json ]] && extra+=(--generate-lockfile)
  [[ -n ${version_url[$name]:-} ]] && extra+=(--url "${version_url[$name]}")
  if [[ $name == go_1_* ]]; then
    local latest
    latest=$(latest_go "$name")
    [[ -n $latest ]] || {
      echo "no $name point release found" >&2
      return 1
    }
    extra+=(--version "$latest")
  fi

  # nix-update's merged-patch check imports <nixpkgs>, which CI runners leave off NIX_PATH.
  nixpkgs=$(nix eval --raw --impure --expr "(builtins.getFlake \"$PWD\").inputs.nixpkgs.outPath")
  NIX_PATH="nixpkgs=$nixpkgs${NIX_PATH:+:$NIX_PATH}" \
    nix-update --flake "$name" --override-filename "$dir/default.nix" "${extra[@]}" >&2
  git diff --quiet -- "$dir" && return

  new=$(pin version "$dir/default.nix")
  if [[ -z $new || $new == "$old" ]]; then
    echo "nix-update changed files without changing the version" >&2
    return 1
  fi

  at=$(released "$name")
  if [[ -n $at ]] && (($(date -d "$at" +%s) > $(date +%s) - days * 86400)); then
    echo "$name $new was released $at, under $days days ago" >&2
    git checkout -- "$dir"
    return
  fi

  # nix-update can't see into a gomod2nix.toml.
  if [[ -f $dir/gomod2nix.toml ]]; then
    nix run ".#$name.update-deps" "$PWD/$dir/gomod2nix.toml" >&2
  fi

  local code=0
  nix build --no-link ".#$name" >&2 || code=3
  echo "$name: $old -> $new"
  return "$code"
}

case ${1:-} in
--list) list ;;
--bump) bump "${2:?--bump needs a package name}" ;;
*)
  echo "usage: $0 --list | --bump <name>" >&2
  exit 2
  ;;
esac
