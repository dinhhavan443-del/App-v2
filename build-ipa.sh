#!/bin/bash
# Build PEDINHIOS AIMLOCK thành .ipa CHƯA KÝ.
# Cần: macOS + Xcode (Command Line Tools). Chạy: ./build-ipa.sh
set -euo pipefail

cd "$(dirname "$0")"

PROJECT="AimlockPedinhios.xcodeproj"
SCHEME="AimlockPedinhios"
CONFIG="Release"
OUT="build"
APP_NAME="AimlockPedinhios.app"
IPA="PEDINHIOS-AIMLOCK-v2.6.ipa"

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "Không tìm thấy xcodebuild. Cần macOS có Xcode." >&2
  exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT/derived"

echo "==> Đang build ($CONFIG, không ký)…"
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration "$CONFIG" \
  -sdk iphoneos \
  -derivedDataPath "$OUT/derived" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

APP_PATH="$OUT/derived/Build/Products/$CONFIG-iphoneos/$APP_NAME"
if [ ! -d "$APP_PATH" ]; then
  echo "Build xong nhưng không thấy $APP_NAME" >&2
  exit 1
fi

echo "==> Đóng gói Payload…"
rm -rf "$OUT/Payload"
mkdir -p "$OUT/Payload"
cp -R "$APP_PATH" "$OUT/Payload/"

# Bỏ ký cũ (nếu có) để công cụ sideload ký lại sạch.
rm -rf "$OUT/Payload/$APP_NAME/_CodeSignature"

( cd "$OUT" && zip -qry "$IPA" Payload )
rm -rf "$OUT/Payload"

echo "==> Xong: $OUT/$IPA"
echo "    Ký & cài bằng Sideloadly / AltStore / TrollStore."
