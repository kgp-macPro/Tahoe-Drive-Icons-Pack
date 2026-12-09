#!/bin/zsh
set -euo pipefail

source_dir="${0:A:h}"
repo_root="${source_dir:h:h}"
module_cache="$(mktemp -d "${TMPDIR:-/private/tmp}/tahoe-fat-icons.XXXXXXXX")"
trap 'rm -rf "$module_cache"' EXIT

SWIFT_MODULECACHE_PATH="$module_cache" CLANG_MODULE_CACHE_PATH="$module_cache" \
  swift -module-cache-path "$module_cache" "$source_dir/build.swift" "$repo_root"
