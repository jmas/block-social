#!/bin/sh
# block-social installer for GL.iNet GL-SFT1200 (OpenWrt 18.06 / mips_siflower)
set -e

REPO="${REPO:-jmas/block-social}"
REF="${REF:-main}"
BASE="${BASE_URL:-https://raw.githubusercontent.com/$REPO/$REF/dist}"
TMP="/tmp/block-social-install.$$"
trap 'rm -rf "$TMP"' EXIT

AUTH=""
if [ -n "${GITHUB_TOKEN:-}" ]; then
  AUTH="Authorization: Bearer $GITHUB_TOKEN"
fi

fetch() {
  if [ -n "$AUTH" ]; then
    curl -4 -fsSL --connect-timeout 10 --max-time 60 -H "$AUTH" "$1" -o "$2"
  else
    curl -4 -fsSL --connect-timeout 10 --max-time 60 "$1" -o "$2"
  fi
}

command -v curl >/dev/null 2>&1 || { echo "curl not found"; exit 1; }
command -v opkg >/dev/null 2>&1 || { echo "opkg not found"; exit 1; }

echo "[*] block-social installer ($REPO@$REF)"
mkdir -p "$TMP/ipk"

echo "[*] downloading..."
fetch "$BASE/SHA256SUMS" "$TMP/SHA256SUMS"
fetch "$BASE/block-social.ipk" "$TMP/block-social.ipk"
for f in \
  kmod-lib-textsearch_4.14.90-1_mips_siflower.ipk \
  kmod-ipt-filter_4.14.90-1_mips_siflower.ipk \
  iptables-mod-filter_1.8.2-2_mips_siflower.ipk ; do
  fetch "$BASE/ipk/$f" "$TMP/ipk/$f"
done

echo "[*] verifying checksums..."
( cd "$TMP" && sha256sum -c SHA256SUMS )

# keep user data if upgrading
if [ -d /etc/block-social ]; then
  cp /etc/block-social/blacklist "$TMP/blacklist" 2>/dev/null || true
  cp /etc/block-social/custom-sni "$TMP/custom-sni" 2>/dev/null || true
  cp /etc/block-social/sni.list "$TMP/sni.list" 2>/dev/null || true
  cp /etc/block-social/webpass "$TMP/webpass" 2>/dev/null || true
  cp /etc/block-social/csrf "$TMP/csrf" 2>/dev/null || true
fi

echo "[*] installing dependencies..."
if ! opkg install --force-reinstall "$TMP/ipk/"*.ipk; then
  echo "[!] bundled kmods do not match this kernel; trying repo..."
  opkg update || true
  opkg install kmod-ipt-filter iptables-mod-filter || true
fi

echo "[*] installing block-social..."
opkg install --force-reinstall "$TMP/block-social.ipk"

# pick up new conffiles if opkg preserved modified copies
for f in /etc/block-social/*-opkg; do
  [ -f "$f" ] || continue
  case "$f" in
    */blacklist-opkg|*/sni.list-opkg|*/custom-sni-opkg|*/webpass-opkg|*/csrf-opkg) continue ;;
  esac
  mv "$f" "${f%-opkg}"
done
chmod +x /etc/block-social/*.sh /etc/block-social/block.cgi /etc/block-social/block-social 2>/dev/null

mkdir -p /etc/block-social
cp "$TMP/block-social.ipk" /etc/block-social/block-social.ipk
[ -f "$TMP/blacklist" ] && cp "$TMP/blacklist" /etc/block-social/blacklist
[ -f "$TMP/custom-sni" ] && cp "$TMP/custom-sni" /etc/block-social/custom-sni
[ -f "$TMP/sni.list" ] && cp "$TMP/sni.list" /etc/block-social/sni.list
[ -f "$TMP/webpass" ] && cp "$TMP/webpass" /etc/block-social/webpass && chmod 600 /etc/block-social/webpass
[ -f "$TMP/csrf" ] && cp "$TMP/csrf" /etc/block-social/csrf && chmod 600 /etc/block-social/csrf

echo "[*] applying..."
[ -x /etc/block-social/harden.sh ] && sh /etc/block-social/harden.sh >/dev/null 2>&1 || true
if [ -x /etc/block-social/block-social ]; then
  /etc/block-social/block-social update || true
fi

echo
echo "block-social installed."
echo "Web UI: http://192.168.8.1:8080/cgi-bin/block"
echo "Login:  admin"
if [ -f /etc/block-social/webpass.txt ]; then
  echo "Password: $(cat /etc/block-social/webpass.txt)"
else
  echo "Password: unchanged (see /etc/block-social/webpass.txt)"
fi
