#!/bin/sh
# block-social: optional WAN hardening (idempotent)

CHANGED=0

# Remove legacy all-ports DMZ / dev-server forwards by name
for name in GL-DMZ GL-macbook.pro; do
  while :; do
    idx=$(uci show firewall 2>/dev/null | sed -n "s/^firewall\.@redirect\[\([0-9]*\)\]\.name='$name'$/\1/p" | head -1)
    [ -n "$idx" ] || break
    uci delete "firewall.@redirect[$idx]" 2>/dev/null || break
    CHANGED=1
  done
done

# Close router admin/service ports from WAN
if ! uci show firewall 2>/dev/null | grep -q "name='Block-WAN-Admin-TCP'"; then
  uci add firewall rule >/dev/null
  uci set firewall.@rule[-1].name='Block-WAN-Admin-TCP'
  uci set firewall.@rule[-1].src='wan'
  uci set firewall.@rule[-1].proto='tcp'
  uci set firewall.@rule[-1].dest_port='22 53 80 443 445 8080 8443'
  uci set firewall.@rule[-1].target='DROP'
  uci set firewall.@rule[-1].enabled='1'
  CHANGED=1
fi
if ! uci show firewall 2>/dev/null | grep -q "name='Block-WAN-Admin-UDP'"; then
  uci add firewall rule >/dev/null
  uci set firewall.@rule[-1].name='Block-WAN-Admin-UDP'
  uci set firewall.@rule[-1].src='wan'
  uci set firewall.@rule[-1].proto='udp'
  uci set firewall.@rule[-1].dest_port='53 137 138 139 445'
  uci set firewall.@rule[-1].target='DROP'
  uci set firewall.@rule[-1].enabled='1'
  CHANGED=1
fi
if [ "$CHANGED" = "1" ]; then
  uci commit firewall
  /etc/init.d/firewall reload >/dev/null 2>&1
fi

# Remote management / shells
/etc/init.d/gl-cloud stop >/dev/null 2>&1
/etc/init.d/gl-cloud disable >/dev/null 2>&1
/etc/init.d/rtty stop >/dev/null 2>&1
/etc/init.d/rtty disable >/dev/null 2>&1
