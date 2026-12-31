#!/usr/bin/env bash
# 构建 iOS 未签名 IPA（PC Monitor 3.0）
# 需要 macOS + Xcode；签名需要 Apple 开发者证书与描述文件。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IOS_DIR="$ROOT/PC-Monitor-3.0/ios/ios-app"
SCHEME="PCMonitor"

cd "$IOS_DIR"
if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate
else
  echo "[warn] 未安装 xcodegen，沿用已有的 .xcodeproj"
fi

xcodebuild -project "${SCHEME}.xcodeproj" \
  -scheme "$SCHEME" \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  build

APP="build/Build/Products/Release-iphoneos/${SCHEME}.app"
if [ ! -d "$APP" ]; then
  echo "构建产物不存在：$APP"
  exit 1
fi

mkdir -p build/Payload
rm -rf "build/Payload/${SCHEME}.app"
cp -R "$APP" build/Payload/
(cd build && zip -qr "${SCHEME}-unsigned.ipa" Payload)
echo "IPA（未签名）：$IOS_DIR/build/${SCHEME}-unsigned.ipa"
echo "说明：未签名 IPA 无法直接安装到真机，需要使用自己的开发者证书重签。"
