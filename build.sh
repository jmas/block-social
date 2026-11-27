#!/bin/sh
set -e
cd "$(dirname "$0")"
SRC=src
DIST=dist
mkdir -p "$DIST/ipk"
cp "$SRC/data/etc/block-social/ipk/"*.ipk "$DIST/ipk/"

find "$SRC/data" -type f | sed "s#^$SRC/data##" | sort > "$SRC/control/conffiles"

rm -f "$SRC/control.tar.gz" "$SRC/data.tar.gz" "$SRC/block-social.ipk"
( cd "$SRC/control" && COPYFILE_DISABLE=1 tar --format=ustar -czf ../control.tar.gz . )
( cd "$SRC/data" && COPYFILE_DISABLE=1 tar --format=ustar -czf ../data.tar.gz . )

rm -rf "$SRC/ipkroot"
mkdir "$SRC/ipkroot"
cp "$SRC/debian-binary" "$SRC/control.tar.gz" "$SRC/data.tar.gz" "$SRC/ipkroot/"
( cd "$SRC/ipkroot" && COPYFILE_DISABLE=1 tar --format=ustar -czf ../block-social.ipk . )

cp "$SRC/block-social.ipk" "$DIST/block-social.ipk"

cd "$DIST"
if command -v sha256sum >/dev/null 2>&1; then
  sha256sum block-social.ipk ipk/*.ipk > SHA256SUMS
else
  shasum -a 256 block-social.ipk ipk/*.ipk > SHA256SUMS
fi
echo "Built $DIST/block-social.ipk"
