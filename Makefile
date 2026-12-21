.PHONY: generate build package verify run

generate:
	xcodegen generate

build: generate
	xcodebuild -project QuantMac.xcodeproj -scheme QuantMac -configuration Debug -derivedDataPath build -destination 'platform=macOS' CODE_SIGN_IDENTITY='-' CODE_SIGNING_REQUIRED=NO build

package:
	chmod +x scripts/package_app.sh
	scripts/package_app.sh

verify: build
	./build/Build/Products/Debug/QuantMac.app/Contents/MacOS/QuantMac --headless-verify --sample-dir "$(PWD)/SampleData" --out /tmp/quantmac-verify.json

run: build
	open ./build/Build/Products/Debug/QuantMac.app
