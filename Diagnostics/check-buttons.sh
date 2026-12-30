#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Build
xcrun swiftc Sources/{Keys,ShortReports}.swift Diagnostics/Buttons/{Check,main}.swift -o Build/CheckDirections
exec Build/CheckDirections
