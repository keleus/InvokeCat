#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="InvokeCat"
ARCH_MODE="universal"
VERSION=""
SKIP_BUILD=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --arch)
      ARCH_MODE="${2:-}"
      shift 2
      ;;
    --version)
      VERSION="${2:-}"
      shift 2
      ;;
    --skip-build)
      SKIP_BUILD=true
      shift
      ;;
    *)
      echo "Usage: $0 [--version X.Y.Z] [--arch universal|arm64|x86_64] [--skip-build]" >&2
      exit 1
      ;;
  esac
done

if [[ -z "$VERSION" ]]; then
  VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT_DIR/Resources/Info.plist")"
fi
CLEAN_VERSION="${VERSION#v}"

DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
STAGING_DIR="$DIST_DIR/dmg-staging"
DMG_NAME="$APP_NAME-v$CLEAN_VERSION-$ARCH_MODE.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"
SHA_PATH="$DMG_PATH.sha256"

if [[ "$SKIP_BUILD" != true ]]; then
  "$ROOT_DIR/scripts/bundle.sh" release --arch "$ARCH_MODE" --ad-hoc --version "$CLEAN_VERSION"
fi

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "Error: app bundle not found at $APP_BUNDLE" >&2
  exit 1
fi

echo "==> Verifying code signature..."
codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> Preparing DMG staging directory..."
rm -rf "$STAGING_DIR" "$DMG_PATH" "$SHA_PATH"
mkdir -p "$STAGING_DIR"

/usr/bin/ditto "$APP_BUNDLE" "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"

cat > "$STAGING_DIR/安装与授权说明.txt" <<'EOF'
InvokeCat 安装说明
==================

1. 将 InvokeCat.app 拖入右侧的 Applications（应用程序）文件夹。

2. 首次启动授权（由于未购买 Apple Developer ID 公证证书）：
   通过浏览器下载的 DMG 会带有 macOS 隔离属性，双击可能提示「已损坏」或「无法验证开发者」。
   请在「终端」中执行以下命令解除隔离，然后正常打开 InvokeCat：

     xattr -cr /Applications/InvokeCat.app

3. 授予辅助功能权限：
   首次使用鼠标划词、剪切板自动粘贴与清洁模式时，请在
   「系统设置 → 隐私与安全性 → 辅助功能」中勾选 InvokeCat。

4. 后续版本更新：
   直接点击菜单栏「检查更新…」或在「偏好设置 → 通用 → 软件更新」一键在线升级即可，
   内置自更新不会触发隔离拦截，无需再次执行 xattr 命令。
EOF

echo "==> Creating compressed DMG at $DMG_PATH..."
/usr/bin/hdiutil create \
  -volname "$APP_NAME v$CLEAN_VERSION" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH"

rm -rf "$STAGING_DIR"

echo "==> Computing SHA-256 checksum..."
(
  cd "$DIST_DIR"
  shasum -a 256 "$DMG_NAME" > "$(basename "$SHA_PATH")"
)

echo "==> DMG packaging complete!"
echo "    DMG:    $DMG_PATH"
echo "    SHA256: $(cat "$SHA_PATH")"
