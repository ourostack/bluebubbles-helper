#!/bin/bash
# ouro/build.sh <output folder>: builds BlueBubblesHelper.dylib and its md5, then runs the socket test on it.
# Needs Xcode (for Apple's private framework stubs). Sends nothing and doesn't touch Messages.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); mkdir -p "$1"; out=$(cd "$1" && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
echo "ouro-helper: 0.0.21 plus text styles and whole commands" > "$t/mark"     # how install.sh tells our builds from BlueBubbles' own
cd "$here/../Messages/MacOS-11+"
sdk=$(xcrun --show-sdk-path); H=BlueBubblesHelper; S=Pods/CocoaAsyncSocket/Source/GCD
xcrun clang -dynamiclib -arch arm64e -arch arm64 -arch x86_64 -mmacosx-version-min=12.0 -isysroot "$sdk" \
  -fobjc-arc -fmodules -Os -DDEBUG -w -Wno-error=int-conversion -Wno-error=incompatible-pointer-types \
  -include $H/PrefixHeader.pch -I $H -I $H/ZKSwizzle -I $H/SocialAppsCore -I Pods/Headers/Public -I Pods/Headers/Public/CocoaAsyncSocket -I $S \
  -iframework "$sdk/System/Library/PrivateFrameworks" -iframework /System/Library/PrivateFrameworks \
  $(find $H -name '*.m') $S/*.m \
  -framework AppKit -framework Foundation -framework CoreServices -framework Security -framework CFNetwork -framework CoreLocation -framework CoreSpotlight \
  -framework IMCore -framework IDS -framework FMF -framework IMSharedUtilities -framework IMDPersistence \
  -sectcreate __TEXT __ouro "$t/mark" -install_name @rpath/BlueBubblesHelper.dylib -o "$out/BlueBubblesHelper.dylib"
codesign -f -s - "$out/BlueBubblesHelper.dylib"
md5 -q "$out/BlueBubblesHelper.dylib" | tr -d '\n' > "$out/BlueBubblesHelper.dylib.md5"
xcrun clang -fobjc-arc -w -mmacosx-version-min=12.0 -framework Foundation -sectcreate __TEXT __info_plist "$here/test/Info.plist" "$here/test/harness.m" -o "$out/harness"
python3 "$here/test/run.py" "$out/harness" "$out/BlueBubblesHelper.dylib"
