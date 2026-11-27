#!/bin/sh
# block-social uninstaller
set -e
/etc/init.d/block-social stop 2>/dev/null || true
/etc/init.d/block-social disable 2>/dev/null || true
opkg remove block-social 2>/dev/null || true
sed -i '/block-social/d' /etc/rc.local 2>/dev/null || true
rm -f /www/cgi-bin/block /usr/bin/block-social
if [ "$1" = "--purge" ]; then
  rm -rf /etc/block-social
  echo "block-social removed (config purged)."
else
  echo "block-social removed. Config kept in /etc/block-social (use --purge to delete)."
fi
echo "Note: WAN hardening firewall rules were not removed."
