.PHONY: generate build package verify run local test research previews

generate:
	xcodegen generate

build:
	xcodebuild -project QuantMac.xcodeproj -scheme QuantMac -configuration Debug -derivedDataPath build -destination 'platform=macOS' CODE_SIGN_IDENTITY='-' CODE_SIGNING_REQUIRED=NO build

package:
	chmod +x scripts/package_app.sh
	scripts/package_app.sh

verify: build
	./build/Build/Products/Debug/QuantMac.app/Contents/MacOS/QuantMac --headless-verify --sample-dir "$(PWD)/SampleData" --out /tmp/quantmac-verify.json

run: build
	open ./build/Build/Products/Debug/QuantMac.app

local:
	bash scripts/build-local.sh

test:
	bash scripts/test.sh

research:
	bash scripts/research.sh

previews:
	mkdir -p .build/previews
	xcrun swiftc -j 5 -swift-version 5 -target "$$(uname -m)-apple-macos14.0" -parse-as-library QuantMac/*/*.swift Tests/Render.swift -o .build/render
	.build/render .build/previews
