#!/bin/bash
# Build IPA chưa ký cho Aimlock Pedinhios — chạy trên macOS có Xcode.
set -euo pipefail

cd "$(dirname "$0")"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "[*] chưa có xcodegen, cài bằng brew..."
  brew install xcodegen
fi

echo "[1/4] generate project"
xcodegen generate

echo "[2/4] build Release (arm64)"
rm -rf build out
xcodebuild \
  -project AimlockPedinhios.xcodeproj \
  -scheme AimlockPedinhios \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

echo "[3/4] đóng gói"
mkdir -p out/Payload
cp -R build/Build/Products/Release-iphoneos/AimlockPedinhios.app out/Payload/
rm -rf out/Payload/AimlockPedinhios.app/_CodeSignature
codesign --force --sign - \
  --entitlements Sources/Resources/AimlockPedinhios.entitlements \
  out/Payload/AimlockPedinhios.app

echo "[4/4] zip"
(cd out && zip -qry ../AimlockPedinhios-unsigned.ipa Payload)
ls -lh AimlockPedinhios-unsigned.ipa
echo "XONG -> AimlockPedinhios-unsigned.ipa"
