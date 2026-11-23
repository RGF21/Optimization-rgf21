#!/usr/bin/env bash
# Builds RGF21.exe (needs the .NET SDK 8+; works on Linux, macOS or Windows). Output: launcher/out/RGF21.exe
set -euo pipefail
cd "$(dirname "$0")"
dotnet build CaliTweaks.csproj -c Release -o out
echo "Built: $(pwd)/out/RGF21.exe"
