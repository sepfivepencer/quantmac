#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -parse-as-library -j 5 \
  QuantMac/{Analysis,Agent,Models,Import,Support,Market}/*.swift \
  QuantMac/Lab/{Market,Engine,Paper,Report,LabModel,Context}.swift QuantMac/Views/Theme.swift QuantMac/Study/{Course,Archive,Practice,Notion}.swift Tests/{LabTests,StudyTests}.swift -o .build/lab-tests
.build/lab-tests "$@"
