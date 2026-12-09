#!/usr/bin/env bash
# Runs the ShlumCore package tests with the Windows Swift toolchain (Git Bash).
# Swift on Windows links against MSVC and the Windows SDK; this script finds the newest
# installed copies and exports the variables swiftc and lld-link need.
# Extra arguments go to `swift test`, for example: scripts/swift-test-windows.sh --filter MathCoreTests
set -euo pipefail

msvc=""
for edition in BuildTools Community Professional Enterprise; do
  for base in "/c/Program Files (x86)/Microsoft Visual Studio/2022/$edition" "/c/Program Files/Microsoft Visual Studio/2022/$edition"; do
    if [ -d "$base/VC/Tools/MSVC" ]; then
      msvc="$base/VC/Tools/MSVC/$(ls "$base/VC/Tools/MSVC" | sort -V | tail -n 1)"
      break 2
    fi
  done
done
[ -n "$msvc" ] || { echo "MSVC tools not found (install Visual Studio Build Tools with the C++ workload)" >&2; exit 1; }

kits="/c/Program Files (x86)/Windows Kits/10"
sdk=$(ls "$kits/Lib" | sort -V | tail -n 1)

win() { cygpath -w "$1"; }
export VCToolsInstallDir="$(win "$msvc")\\"
export UniversalCRTSdkDir="$(win "$kits")\\"
export WindowsSdkDir="$UniversalCRTSdkDir"
export UCRTVersion="$sdk"
export WindowsSDKVersion="$sdk\\"
export LIB="$(win "$msvc/lib/x64");$(win "$kits/Lib/$sdk/ucrt/x64");$(win "$kits/Lib/$sdk/um/x64")"
export INCLUDE="$(win "$msvc/include");$(win "$kits/Include/$sdk/ucrt");$(win "$kits/Include/$sdk/um");$(win "$kits/Include/$sdk/shared")"

cd "$(dirname "$0")/../Packages/ShlumCore"
swift test "$@"
