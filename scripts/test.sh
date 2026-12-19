#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

mkdir -p .build/module-cache
export CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.build/module-cache"

DEV_DIR="$(xcode-select -p)"
EXTRA_ARGS=(
    --disable-sandbox
    --disable-xctest
    --enable-swift-testing
    -Xswiftc -module-cache-path -Xswiftc "$ROOT_DIR/.build/module-cache"
)

if [[ -d "$DEV_DIR/Library/Developer/Frameworks/Testing.framework" ]]; then
    EXTRA_ARGS+=(
        -Xswiftc -F -Xswiftc "$DEV_DIR/Library/Developer/Frameworks"
        -Xlinker -F -Xlinker "$DEV_DIR/Library/Developer/Frameworks"
        -Xlinker -rpath -Xlinker "$DEV_DIR/Library/Developer/Frameworks"
    )
fi

if [[ -d "$DEV_DIR/Library/Developer/usr/lib" ]]; then
    EXTRA_ARGS+=(
        -Xlinker -rpath -Xlinker "$DEV_DIR/Library/Developer/usr/lib"
    )
fi

swift test "${EXTRA_ARGS[@]}" "$@"
