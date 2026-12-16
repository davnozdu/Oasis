#!/bin/sh
# Builds the Magisk module zip from module/. Usage: tools/build_module_zip.sh [version]   -> dist/onyxepd-<version>.zip
# Needs module/camprobe.jar (CI builds it from module/camprobe/*.java; locally copy it from a device or CI artifact).
set -eu
cd "$(dirname "$0")/.."
VER=${1:-$(sed -n 's/^version=//p' module/module.prop)}
[ -f module/camprobe.jar ] || { echo "module/camprobe.jar missing (built by CI from module/camprobe/*.java)"; exit 1; }
OUT=dist; STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$OUT"
cp -R module/. "$STAGE/"
rm -rf "$STAGE/camprobe" "$STAGE/README.md"                # sources and docs are not needed on the device
sed -i.bak "s/^version=.*/version=$VER/" "$STAGE/module.prop" && rm -f "$STAGE/module.prop.bak"
CODE=$(printf '%s' "$VER" | tr -cd '0-9' | cut -c1-6); [ -n "$CODE" ] || CODE=1
sed -i.bak "s/^versionCode=.*/versionCode=$CODE/" "$STAGE/module.prop" && rm -f "$STAGE/module.prop.bak"
ZIP="$OUT/onyxepd-$VER.zip"
rm -f "$ZIP"
( cd "$STAGE" && zip -q -r -X "$OLDPWD/$ZIP" . -x '.*' )
( cd "$OUT" && shasum -a 256 "onyxepd-$VER.zip" > "onyxepd-$VER.zip.sha256" )
echo "built $ZIP"; unzip -l "$ZIP" | tail -n +4 | awk '{print $4}' | sed '/^$/d' | head -40
