#!/bin/sh
# Writes update.json for Magisk's in-app updater. Usage: tools/make_update_json.sh vX.Y[.Z]
set -eu
TAG=$1; REPO=davnozdu/Oasis
CODE=$(printf '%s' "${TAG#v}" | awk -F. '{printf "%d", $1*10000 + $2*100 + $3}')
cat > "$(dirname "$0")/../update.json" <<JSON
{
  "version": "$TAG",
  "versionCode": $CODE,
  "zipUrl": "https://github.com/$REPO/releases/download/$TAG/onyxepd-$TAG.zip",
  "changelog": "https://raw.githubusercontent.com/$REPO/main/docs/RELEASE_NOTES.md"
}
JSON
echo "update.json: $TAG versionCode=$CODE"
