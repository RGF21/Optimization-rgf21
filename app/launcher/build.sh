#!/usr/bin/env bash
# Builds RGF21.exe (needs Python 3 and the .NET SDK 8+; works on Linux, macOS or Windows).
# 1) build/build.py makes release/rgf21.cmd with the packs embedded, 2) the launcher embeds that file.
# Output: app/launcher/out/RGF21.exe
set -euo pipefail
cd "$(dirname "$0")"
python3 ../../build/build.py
dotnet build CaliTweaks.csproj -c Release -o out
echo "Built: $(pwd)/out/RGF21.exe"
