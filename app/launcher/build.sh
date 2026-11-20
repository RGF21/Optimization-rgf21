#!/usr/bin/env bash
# Builds CaliTweaks.exe (needs the .NET SDK 8+; works on Linux, macOS or Windows). Output: launcher/out/CaliTweaks.exe
set -euo pipefail
cd "$(dirname "$0")"
dotnet build CaliTweaks.csproj -c Release -o out
echo "Built: $(pwd)/out/CaliTweaks.exe"
