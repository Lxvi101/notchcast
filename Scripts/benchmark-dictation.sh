#!/bin/bash
set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
if (( $# < 1 || $# > 4 )); then
    printf 'Usage: %s AUDIO [HELPER_APP] [MODEL_DIRECTORY] [MODEL]\n' "${0##*/}" >&2
    exit 2
fi
helper=${2:-"$repo/build/DerivedData/Build/Products/Debug/Notchcast Dev.app/Contents/Helpers/Notchcast Dev Dictation.app"}
models=${3:-"$HOME/Library/Caches/dev.levi.XNotch.Notchcast.dev/Dictation"}
binary=$(mktemp /tmp/notchcast-dictation-benchmark.XXXXXX)
trap 'rm -f "$binary"' EXIT
swiftc -O -swift-version 6 -target "$(uname -m)-apple-macos26.0" \
    "$repo/Tests/DictationPerformanceTests.swift" \
    "$repo/Notchcast/Platform/ProcessExit.swift" \
    "$repo/Notchcast/Features/Dictation/Model/DictationModel.swift" \
    "$repo/Notchcast/Features/Dictation/Service/DictationWire.swift" -o "$binary"
"$binary" "$1" "$helper" "$models" "${4:-all}"
