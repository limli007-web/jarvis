#!/bin/bash
# 下載官方編譯好的 XcodeGen（同時支援 arm64 與 Intel），核對雜湊後印出執行檔所在資料夾。
# Homebrew 已不提供 Intel 版，從原始碼編譯要 6 分鐘以上，還可能卡住。
set -euo pipefail
version=2.49.1
sum=0000000000000000000000000000000000000000000000000000000000000000
tmp=$(mktemp -d)
curl -fsSL --retry 3 --max-time 300 -o "$tmp/x.zip" \
  "https://github.com/yonaskolb/XcodeGen/releases/download/$version/xcodegen.zip"
shasum -a 256 "$tmp/x.zip" >&2
echo "$sum  $tmp/x.zip" | shasum -a 256 -c - >&2
unzip -q "$tmp/x.zip" -d "$tmp/x"
dirname "$(find "$tmp/x" -type f -path '*/bin/xcodegen' | head -1)"
