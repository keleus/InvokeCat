#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="InvokeCat"
BUILD_CONFIG="release"
INSTALL_APP=false
ARCH_MODE="host"
FORCE_ADHOC=false
VERSION_OVERRIDE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install)
      INSTALL_APP=true
      shift
      ;;
    --universal)
      ARCH_MODE="universal"
      shift
      ;;
    --arch)
      ARCH_MODE="${2:-}"
      if [[ "$ARCH_MODE" != "universal" && "$ARCH_MODE" != "arm64" && "$ARCH_MODE" != "x86_64" && "$ARCH_MODE" != "host" ]]; then
        echo "Error: --arch must be one of: universal, arm64, x86_64, host" >&2
        exit 1
      fi
      shift 2
      ;;
    --ad-hoc)
      FORCE_ADHOC=true
      shift
      ;;
    --version)
      VERSION_OVERRIDE="${2:-}"
      shift 2
      ;;
    debug|release)
      BUILD_CONFIG="$1"
      shift
      ;;
    *)
      echo "Usage: $0 [debug|release] [--install] [--universal | --arch universal|arm64|x86_64] [--ad-hoc] [--version X.Y.Z]" >&2
      exit 1
      ;;
  esac
done

DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

cd "$ROOT_DIR"
EXTRA_FLAGS=()
if [[ -n "${SWIFTPM_CACHE_DIR:-}" ]]; then
  mkdir -p "$SWIFTPM_CACHE_DIR/module" "$SWIFTPM_CACHE_DIR/swiftpm"
  export CLANG_MODULE_CACHE_PATH="$SWIFTPM_CACHE_DIR/module"
  export SWIFTPM_MODULECACHE_OVERRIDE="$SWIFTPM_CACHE_DIR/module"
  EXTRA_FLAGS=(--disable-sandbox --cache-path "$SWIFTPM_CACHE_DIR/swiftpm" --config-path "$SWIFTPM_CACHE_DIR/swiftpm" --security-path "$SWIFTPM_CACHE_DIR/swiftpm")
fi

ARCH_FLAGS=()
case "$ARCH_MODE" in
  universal)
    ARCH_FLAGS=(--arch arm64 --arch x86_64)
    ;;
  arm64|x86_64)
    ARCH_FLAGS=(--arch "$ARCH_MODE")
    ;;
  host)
    ;;
esac

echo "==> Building $APP_NAME ($BUILD_CONFIG, arch: $ARCH_MODE)..."
swift build -c "$BUILD_CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} ${EXTRA_FLAGS[@]+"${EXTRA_FLAGS[@]}"}

BIN_DIR="$(swift build -c "$BUILD_CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} ${EXTRA_FLAGS[@]+"${EXTRA_FLAGS[@]}"} --show-bin-path)"
BIN_PATH="$BIN_DIR/$APP_NAME"

if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: compiled binary not found at $BIN_PATH" >&2
  exit 1
fi

if [[ "$ARCH_MODE" == "universal" ]]; then
  echo "==> Verifying universal binary slices..."
  LIPO_INFO="$(lipo -info "$BIN_PATH")"
  echo "    $LIPO_INFO"
  if [[ "$LIPO_INFO" != *"arm64"* || "$LIPO_INFO" != *"x86_64"* ]]; then
    echo "Error: expected both arm64 and x86_64 slices in universal binary." >&2
    exit 1
  fi
fi

echo "==> Creating app bundle at $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

if [[ -n "$VERSION_OVERRIDE" ]]; then
  CLEAN_VERSION="${VERSION_OVERRIDE#v}"
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $CLEAN_VERSION" "$CONTENTS_DIR/Info.plist"
fi

# Generate native macOS AppIcon.icns using CoreGraphics
ICONSET_DIR="$DIST_DIR/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

SWIFT_ICON_FLAGS=()
if [[ -n "${CLANG_MODULE_CACHE_PATH:-}" ]]; then
  SWIFT_ICON_FLAGS=(-module-cache-path "$CLANG_MODULE_CACHE_PATH")
fi

swift ${SWIFT_ICON_FLAGS[@]+"${SWIFT_ICON_FLAGS[@]}"} - "$ICONSET_DIR" <<'SWIFT'
import AppKit
import ImageIO
import UniformTypeIdentifiers

let outDir = CommandLine.arguments[1]
let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

let colorSpace = CGColorSpaceCreateDeviceRGB()

for (filename, px) in sizes {
    let fpx = CGFloat(px)
    guard let ctx = CGContext(
        data: nil,
        width: px,
        height: px,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { continue }

    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx

    let rect = NSRect(x: 0, y: 0, width: fpx, height: fpx)
    let inset = fpx * 0.08
    let rounded = NSBezierPath(
        roundedRect: rect.insetBy(dx: inset, dy: inset),
        xRadius: fpx * 0.22,
        yRadius: fpx * 0.22
    )
    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.28, alpha: 1.0),
        NSColor(calibratedRed: 0.26, green: 0.22, blue: 0.52, alpha: 1.0),
        NSColor(calibratedRed: 0.48, green: 0.31, blue: 0.72, alpha: 1.0)
    ])!
    gradient.draw(in: rounded, angle: -45)

    // Draw crisp geometric cat silhouette
    let catPath = NSBezierPath()
    let cx = fpx * 0.5
    let cy = fpx * 0.45
    let r = fpx * 0.22

    // Head circle
    catPath.appendOval(in: NSRect(x: cx - r, y: cy - r * 0.85, width: r * 2, height: r * 1.75))

    // Left ear
    let leftEar = NSBezierPath()
    leftEar.move(to: NSPoint(x: cx - r * 0.9, y: cy + r * 0.15))
    leftEar.line(to: NSPoint(x: cx - r * 0.78, y: cy + r * 1.15))
    leftEar.line(to: NSPoint(x: cx - r * 0.12, y: cy + r * 0.65))
    leftEar.close()

    // Right ear
    let rightEar = NSBezierPath()
    rightEar.move(to: NSPoint(x: cx + r * 0.9, y: cy + r * 0.15))
    rightEar.line(to: NSPoint(x: cx + r * 0.78, y: cy + r * 1.15))
    rightEar.line(to: NSPoint(x: cx + r * 0.12, y: cy + r * 0.65))
    rightEar.close()

    NSColor.white.withAlphaComponent(0.95).setFill()
    catPath.fill()
    leftEar.fill()
    rightEar.fill()

    // Eyes
    let eyeR = r * 0.15
    NSColor(calibratedRed: 0.20, green: 0.18, blue: 0.40, alpha: 1.0).setFill()
    NSBezierPath(ovalIn: NSRect(x: cx - r * 0.42 - eyeR, y: cy + r * 0.02 - eyeR, width: eyeR * 2, height: eyeR * 2)).fill()
    NSBezierPath(ovalIn: NSRect(x: cx + r * 0.42 - eyeR, y: cy + r * 0.02 - eyeR, width: eyeR * 2, height: eyeR * 2)).fill()

    NSGraphicsContext.restoreGraphicsState()

    if let cgImg = ctx.makeImage() {
        let url = URL(fileURLWithPath: "\(outDir)/\(filename)") as CFURL
        let dpi: CGFloat = filename.contains("@2x") ? 144.0 : 72.0
        let props: [CFString: Any] = [
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi
        ]
        if let dest = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, cgImg, props as CFDictionary)
            CGImageDestinationFinalize(dest)
        }
    }
}
SWIFT

if command -v iconutil >/dev/null 2>&1 && iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns" 2>/dev/null; then
  :
elif command -v sips >/dev/null 2>&1; then
  sips -s format icns "$ICONSET_DIR/icon_512x512@2x.png" --out "$RESOURCES_DIR/AppIcon.icns" >/dev/null
fi
rm -rf "$ICONSET_DIR"

if [[ "$FORCE_ADHOC" == true ]]; then
  echo "==> Signing app with ad-hoc signature (public distribution)..."
  codesign --force --deep --sign - "$APP_BUNDLE"
else
  SIGN_IDENTITY="${CODESIGN_IDENTITY:-}"
  if [[ -z "$SIGN_IDENTITY" ]]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 '"InvokeCat Local Signing"' | sed -E 's/.*"([^"]+)".*/\1/' || true)"
  fi
  if [[ -z "$SIGN_IDENTITY" ]]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 '"Apple Development:' | sed -E 's/.*"([^"]+)".*/\1/' || true)"
  fi

  if [[ -n "$SIGN_IDENTITY" ]]; then
    echo "==> Signing app with persistent identity: $SIGN_IDENTITY"
    codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
  else
    echo "==> Warning: No persistent signing identity found; falling back to ad-hoc signing."
    echo "    Run ./scripts/setup-signing.sh once so macOS Accessibility permissions persist across rebuilds."
    codesign --force --deep --sign - "$APP_BUNDLE"
  fi
fi

echo "==> Done! App bundle created at:"
echo "    $APP_BUNDLE"

if [[ "$INSTALL_APP" == true ]]; then
  echo "==> Installing to /Applications/$APP_NAME.app..."
  pkill -x "$APP_NAME" 2>/dev/null || true
  pkill -x "InvokeCatHelper" 2>/dev/null || true
  sleep 0.5
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP_BUNDLE" "/Applications/$APP_NAME.app"
  open "/Applications/$APP_NAME.app"
  echo "==> Installed and launched /Applications/$APP_NAME.app"
else
  echo "    Run with: open \"$APP_BUNDLE\"  (or pass --install to install to /Applications)"
fi
