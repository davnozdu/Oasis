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
cp LICENSE "$STAGE/LICENSE"
rm -rf "$STAGE/camprobe" "$STAGE/README.md"                # sources and docs are not needed on the device
sed -i.bak "s/^version=.*/version=$VER/" "$STAGE/module.prop" && rm -f "$STAGE/module.prop.bak"
CODE=$(printf '%s' "${VER#v}" | awk -F. '{printf "%d", $1*10000 + $2*100 + $3}')   # v1.3 -> 10300, same rule as make_update_json.sh
sed -i.bak "s/^versionCode=.*/versionCode=$CODE/" "$STAGE/module.prop" && rm -f "$STAGE/module.prop.bak"
ZIP="$OUT/onyxepd-$VER.zip"
rm -f "$ZIP"
( cd "$STAGE" && zip -q -r -X "$OLDPWD/$ZIP" . -x '.*' )
( cd "$OUT" && shasum -a 256 "onyxepd-$VER.zip" > "onyxepd-$VER.zip.sha256" )
echo "built $ZIP"; unzip -l "$ZIP" | tail -n +4 | awk '{print $4}' | sed '/^$/d' | head -40
