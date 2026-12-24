#!/bin/bash
# 下載離線語音模型（Kokoro 82M v1.1 zh，Apache-2.0），核對雜湊後只留下需要的檔案。
# 用完整精度版：實測比 int8 版快約 3 倍，int8 會趕不上播放。
set -euo pipefail
cd "$(dirname "$0")/.."
name=kokoro-multi-lang-v1_1
sum=b78e1ac42b852e839cceaafbe88f66806bf5860992d1d7b9a3f2ad1198427aed
tmp=$(mktemp -d)
curl -fsSL --retry 3 -o "$tmp/m.tar.bz2" \
  "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/$name.tar.bz2"
echo "$sum  $tmp/m.tar.bz2" | shasum -a 256 -c -
tar -xjf "$tmp/m.tar.bz2" -C "$tmp"
rm -rf VoiceModel && mkdir VoiceModel
for f in model.onnx voices.bin tokens.txt lexicon-zh.txt lexicon-us-en.txt \
         phone-zh.fst date-zh.fst number-zh.fst LICENSE; do
  cp "$tmp/$name/$f" VoiceModel/
done
rm -rf "$tmp"
