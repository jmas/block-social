#!/bin/sh
# block-social: boot/upgrade recovery
DIR=/etc/block-social

# 1) install SNI dependencies if missing (bundled first, repo as fallback)
if ! iptables -m string --help >/dev/null 2>&1; then
  for f in "$DIR"/ipk/*.ipk; do
    [ -f "$f" ] && opkg install --force-reinstall --force-depends "$f" >/dev/null 2>&1
  done
fi
if ! iptables -m string --help >/dev/null 2>&1; then
  opkg update >/dev/null 2>&1
  opkg install kmod-ipt-filter iptables-mod-filter >/dev/null 2>&1
fi

# 1b) if core files were lost, reinstall the preserved package copy
if [ ! -x "$DIR/block.cgi" ] && [ -f "$DIR/block-social.ipk" ]; then
  opkg install --force-reinstall "$DIR/block-social.ipk" >/dev/null 2>&1
fi

# 2) wrappers and init link (may be lost on firmware upgrade)
mkdir -p /www/cgi-bin
ln -sf "$DIR/block.cgi" /www/cgi-bin/block
ln -sf "$DIR/block-social" /usr/bin/block-social
chmod +x "$DIR"/*.sh "$DIR/block.cgi" "$DIR/block-social" 2>/dev/null
if [ ! -e /etc/init.d/block-social ]; then
  ln -sf "$DIR/init.d" /etc/init.d/block-social
fi
chmod +x /etc/init.d/block-social 2>/dev/null
/etc/init.d/block-social enable >/dev/null 2>&1

# 3) optional WAN hardening
[ "$(uci -q get block-social.main.harden)" = "1" ] && sh "$DIR/harden.sh" >/dev/null 2>&1

# 4) apply DNS + SNI
sh "$DIR/apply.sh" >/dev/null 2>&1
