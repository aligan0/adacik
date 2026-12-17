#!/bin/bash
# Renders UI snapshots into the given folder.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${1:?output folder}"; mkdir -p "$OUT"
SRC=$(ls Sources/*.swift | grep -v App.swift)
swiftc -D SNAPSHOT -swift-version 5 -target "$(uname -m)-apple-macos14.0" -Xlinker -weak_framework -Xlinker FoundationModels -o "$OUT/snapshot" $SRC Tools/Snapshot.swift
"$OUT/snapshot" "$OUT"
