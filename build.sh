#!/bin/bash
# 浮岛 Islet 构建脚本
# 用法：在终端里进入本文件夹，运行 ./build.sh
set -e
cd "$(dirname "$0")"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "没有找到 swiftc，请先安装 Xcode 命令行工具："
  echo "  xcode-select --install"
  echo "装好后再运行 ./build.sh"
  exit 1
fi

APP="浮岛 Islet.app"
ARCH="$(uname -m)"
echo "正在构建 $APP（架构 $ARCH）…"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -parse-as-library -target "${ARCH}-apple-macos13.0" DeskIsland.swift \
  -o "$APP/Contents/MacOS/Islet"

# 应用图标（可选，失败不影响构建）
if [ -f icon.png ] && command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
  ICONSET="$(mktemp -d)/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for size in 16 32 64 128 256 512; do
    sips -z $size $size icon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null 2>&1 || true
    double=$((size * 2))
    sips -z $double $double icon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null 2>&1 || true
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null || true
fi

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>浮岛 Islet</string>
    <key>CFBundleDisplayName</key>
    <string>浮岛 Islet</string>
    <key>CFBundleExecutable</key>
    <string>Islet</string>
    <key>CFBundleIdentifier</key>
    <string>com.gene.deskisland</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>2.4</string>
    <key>CFBundleVersion</key>
    <string>24</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSLocationWhenInUseUsageDescription</key>
    <string>浮岛需要你的位置来显示当地天气。Islet uses your location to show local weather.</string>
    <key>NSLocationAlwaysAndWhenInUseUsageDescription</key>
    <string>浮岛需要你的位置来显示当地天气。Islet uses your location to show local weather.</string>
    <key>NSLocationUsageDescription</key>
    <string>浮岛需要你的位置来显示当地天气。Islet uses your location to show local weather.</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP" 2>/dev/null || true

echo "构建完成：$APP"
echo "启动它：open \"$APP\""
echo "建议把 $APP 拖进「应用程序」文件夹，再在菜单栏图标里打开「开机自启」。"
