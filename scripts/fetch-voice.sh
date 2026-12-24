#!/bin/bash
# 下載離線語音模型（Kokoro 82M v1.1 zh，Apache-2.0），核對雜湊後只留下需要的檔案。
set -euo pipefail
cd "$(dirname "$0")/.."
name=kokoro-int8-multi-lang-v1_1
sum=259c9c8bc906d6078e4e0570421885dabb68b539c2f970fcbb890a58eeaf3e9c
tmp=$(mktemp -d)
curl -fsSL --retry 3 -o "$tmp/m.tar.bz2" \
  "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/$name.tar.bz2"
echo "$sum  $tmp/m.tar.bz2" | shasum -a 256 -c -
tar -xjf "$tmp/m.tar.bz2" -C "$tmp"
rm -rf VoiceModel && mkdir VoiceModel
for f in model.int8.onnx voices.bin tokens.txt lexicon-zh.txt lexicon-us-en.txt \
         phone-zh.fst date-zh.fst number-zh.fst LICENSE; do
  cp "$tmp/$name/$f" VoiceModel/
done
rm -rf "$tmp"
