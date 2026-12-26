#!/usr/bin/env bash
# 解析 TierClient 版本号：<上游 Astral 版本>-tc<TierClient 修订号>
#
# - 上游版本自动取自 AstralNext/Astral 的最新 release tag（依次回退到上游 pubspec.yaml、
#   本地 pubspec.yaml 的基础版本），因此上游 Astral 发版后无需手工同步版本号。
# - tc 修订号保存在本地 pubspec.yaml 的 -tc<N.M> 后缀中；仅当 TierClient 自身
#   在上游同一版本上再发版时才需要递增（如 1.0.12-tc1.1）。
# - 输出仅一行版本号，例如 1.0.12-tc1.0。
set -euo pipefail

PUBSPEC="${1:-pubspec.yaml}"
UPSTREAM_REPO="AstralNext/Astral"

current="$(sed -nE 's/^[[:space:]]*version:[[:space:]]*([0-9][^[:space:]#]*).*/\1/p' "$PUBSPEC" | head -1 || true)"
tc_rev="1.0"
if [[ "$current" =~ -tc([0-9]+\.[0-9]+) ]]; then
  tc_rev="${BASH_REMATCH[1]}"
fi
local_base="${current%%-*}"

upstream=""
if command -v gh >/dev/null 2>&1; then
  upstream="$(gh api "repos/${UPSTREAM_REPO}/releases/latest" --jq '.tag_name' 2>/dev/null || true)"
fi
if [[ -z "$upstream" ]]; then
  upstream="$(curl -fsSL -H 'Accept: application/vnd.github+json' \
    "https://api.github.com/repos/${UPSTREAM_REPO}/releases/latest" 2>/dev/null \
    | sed -nE 's/.*"tag_name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' | head -1 || true)"
fi
if [[ -z "$upstream" ]]; then
  upstream="$(curl -fsSL "https://raw.githubusercontent.com/${UPSTREAM_REPO}/main/pubspec.yaml" 2>/dev/null \
    | sed -nE 's/^[[:space:]]*version:[[:space:]]*([0-9][^[:space:]#]*).*/\1/p' | head -1 || true)"
fi

upstream="${upstream#v}"
if [[ ! "$upstream" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  if [[ ! "$local_base" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "无法解析版本号（上游=$upstream，本地=$local_base）" >&2
    exit 1
  fi
  upstream="$local_base"
fi

echo "${upstream}-tc${tc_rev}"
