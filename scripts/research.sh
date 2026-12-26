#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build Resources Reports
if [[ ! -f Resources/market.sqlite ]]; then
  xcrun swiftc QuantMac/Lab/Market.swift Tools/Download.swift -o .build/download
  .build/download Resources/market.sqlite
fi
xcrun swiftc -O QuantMac/Lab/{Market,Engine,Report,Paper}.swift Tools/Research.swift -o .build/research
.build/research Resources/market.sqlite Reports
python3 Tools/verify.py Resources/market.sqlite Reports
