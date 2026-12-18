# Replace an LGPL library in a local Frameflow build

The v0.1.1 source package contains the Frameflow build snapshot, inputs and recipes for the packaged libraries, a Mach-O linkage map, and the mpg123 test patch. The verified procedure below applies to a locally built or locally re-signed developer copy of the ad-hoc candidate. Keep the original app and archive intact. The shipped Developer ID distribution still needs a separate validation.

## Verified mpg123 example

Use an Apple Silicon Mac with the Xcode command-line tools. Extract the matching archive at `upstream/mpg123/1.34.1/mpg123-1.34.1.tar.bz2`. To reproduce the observation, apply `lgpl-replacement/lgpl-replacement-probe.patch` with `patch -p1` at the root of mpg123’s extracted source. A normal compatible user modification needs no probe.

```sh
MACOSX_DEPLOYMENT_TARGET=27.2 ./configure \
  --prefix="$PWD/local" --with-module-suffix=.so --enable-static \
  --with-default-audio=coreaudio --with-cpu=aarch64
make -j4
```

Use a fresh destination for the developer copy. The steps below preserve the entitlements from the original candidate and sign only the developer copy. On a final Developer ID release, the recipient is responsible for the signing of their developer copy.

```sh
original=/path/to/Frameflow.app
work=$(mktemp -d)
app="$work/Frameflow.app"
ditto "$original" "$app"
codesign -d --entitlements - --xml "$original" > "$work/entitlements.plist"
library="$app/Contents/Frameworks/libmpg123.0.dylib"
cp src/libmpg123/.libs/libmpg123.0.dylib "$library"
install_name_tool -id @rpath/libmpg123.0.dylib "$library"
codesign --force --sign - "$library"
codesign --force --sign - --entitlements "$work/entitlements.plist" "$app"
codesign --verify --deep --strict "$app"
open -n -a "$app" --stderr "$work/replacement.log" /path/to/local-test.mp3
```

Confirm the replacement has the right architecture, ABI and dependent library paths with `lipo -archs`, `nm -gU` and `otool -L`. If using the probe, `replacement.log` should contain `FRAMEFLOW_LGPL_REPLACEMENT_LOADED`. Test that the player opens and advances playback. The recorded test used a fixture already present in the local build.

For other LGPL libraries, use the matching sources, applied patches and options in the package. Preserve the packaged filename, compatible exported ABI and expected `@rpath` install ID. Preserve or recreate the bundle-relative `@loader_path` dependencies and sign changed libraries before signing the developer copy. The linkage map identifies callers and the required library names. The Frameflow project and packaging scripts are also included for rebuilding a developer copy with modified dependencies. [LGPL 2.1, section 6](https://spdx.org/licenses/LGPL-2.1.html)
