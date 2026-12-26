#!/bin/zsh
# Build, sign and install Kunyu to ~/Applications, then (re)launch it.
# Signing with a stable identity keeps Accessibility/Microphone grants across rebuilds.
#   ./build.sh               build + install + launch
#   ./build.sh --no-launch   build + install only
#   ./build.sh --build-only  build + sign into build/Kunyu.app; leave the installed app alone
#   ./build.sh --icon        regenerate Resources/AppIcon.icns first
set -euo pipefail
cd "${0:A:h}"

IDENTITY="${IDENTITY:-Apple Development}"
# Compiling MLX's GPU kernels needs full Xcode, even when the Command Line Tools are selected.
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app ]] && ! xcrun -f metal >/dev/null 2>&1; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
BUILD=build/Kunyu.app
DEST="$HOME/Applications/Kunyu.app"

if [[ " $* " == *" --icon "* || ! -f Resources/AppIcon.icns ]]; then
  ICONSET=build/AppIcon.iconset
  rm -rf "$ICONSET" && mkdir -p "$ICONSET" Resources
  swift tools/make_icon.swift build/icon-1024.png
  for px in 16 32 128 256 512; do
    sips -z $px $px build/icon-1024.png --out "$ICONSET/icon_${px}x${px}.png" >/dev/null
    sips -z $((px * 2)) $((px * 2)) build/icon-1024.png --out "$ICONSET/icon_${px}x${px}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
fi

rm -rf "$BUILD"
mkdir -p "$BUILD/Contents/MacOS" "$BUILD/Contents/Resources"
# Universal binary. Apple Silicon (macOS 15+) links FluidAudio and speech-swift for local models;
# Intel (macOS 13+) is compiled without it and only offers the cloud models.
# The classic build system; MLX's GPU kernels are compiled separately below.
SPM=(swift build -c release --arch arm64 --build-system native)
"${SPM[@]}"
cp "$("${SPM[@]}" --show-bin-path)/Kunyu" build/Kunyu-arm64
strip -x build/Kunyu-arm64 2>/dev/null  # local symbols only: 45 MB -> 26 MB
# macOS before 26 lacks this Swift library, so ship it; newer systems use their own copy.
if otool -L build/Kunyu-arm64 | grep -q libswiftCompatibilitySpan; then
  mkdir -p "$BUILD/Contents/Frameworks"
  cp "$(dirname "$(xcrun -f swiftc)")/../lib/swift-6.2/macosx/libswiftCompatibilitySpan.dylib" "$BUILD/Contents/Frameworks/"
  install_name_tool -add_rpath @executable_path/../Frameworks build/Kunyu-arm64 2>/dev/null
  # Ad hoc is enough: the app's signature below seals this exact file, and it saves a password prompt.
  codesign --force --sign - "$BUILD/Contents/Frameworks/libswiftCompatibilitySpan.dylib"
fi
for rpath in ${(f)"$(otool -l build/Kunyu-arm64 | awk '/ path .*\/lib\/swift-[0-9.]+\/macosx /{print $2}')"}; do
  install_name_tool -delete_rpath "$rpath" build/Kunyu-arm64 2>/dev/null  # points into this Mac's Xcode
done
# The few kernels MLX does not compile at run time (~9 source files; needs Xcode and its Metal toolchain:
# `xcodebuild -downloadComponent MetalToolchain`). Flags as in mlx/backend/metal/kernels/CMakeLists.txt.
KERNELS=.build/checkouts/mlx-swift/Source/Cmlx/mlx-generated/metal
rm -rf build/metal && mkdir -p build/metal "$BUILD/Contents/Resources/mlx-swift_Cmlx.bundle"
for src in "$KERNELS"/**/*.metal; do
  xcrun -sdk macosx metal -x metal -fno-fast-math -Wno-c++17-extensions -Wno-c++20-extensions \
    -mmacosx-version-min=15.0 -I"$KERNELS" -c "$src" -o "build/metal/${src:t:r}.air"
done
xcrun -sdk macosx metallib build/metal/*.air -o "$BUILD/Contents/Resources/mlx-swift_Cmlx.bundle/default.metallib"
swiftc -swift-version 5 -O -target x86_64-apple-macosx13.0 -o build/Kunyu-x86_64 Sources/main.swift Sources/LocalSTT.swift
lipo -create build/Kunyu-x86_64 build/Kunyu-arm64 -output "$BUILD/Contents/MacOS/Kunyu"
cp Info.plist "$BUILD/Contents/Info.plist"
cp Resources/AppIcon.icns "$BUILD/Contents/Resources/"
# macOS ties Accessibility/Microphone grants to this rule. The default one names the certificate, which
# contains the Apple ID's email; use the team instead, so any certificate of the team keeps the grants.
# The team is read from the certificate, not from a first signature: each signature can ask for the password.
RULE=()
if [[ "$IDENTITY" != "-" ]]; then
  TEAM=$(security find-certificate -c "$IDENTITY" -p | openssl x509 -noout -subject -nameopt multiline | sed -n 's/^ *organizationalUnitName *= *//p')
  [[ "$TEAM" =~ '^[A-Z0-9]{10}$' ]] || { echo "No developer team in certificate “$IDENTITY”" >&2; exit 1; }
  RULE=(-r="designated => identifier \"me.diskun.kunyu\" and anchor apple generic and certificate leaf[subject.OU] = \"$TEAM\"")
fi
codesign --force --sign "$IDENTITY" "${RULE[@]}" "$BUILD"
codesign --verify --deep --strict "$BUILD"

if [[ " $* " == *" --build-only "* ]]; then echo "Built $PWD/$BUILD"; exit 0; fi

pkill -x Kunyu 2>/dev/null || true
for _ in {1..50}; do pgrep -x Kunyu >/dev/null || break; sleep 0.1; done  # opening too early fails with -600
mkdir -p "$HOME/Applications"
rm -rf "$DEST"
cp -R "$BUILD" "$DEST"
[[ " $* " == *" --no-launch "* ]] || open "$DEST"
echo "Installed $DEST"
