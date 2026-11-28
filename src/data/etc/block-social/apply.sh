#!/bin/sh
# block-social: full apply (DNS + SNI/QUIC)
DIR=/etc/block-social
CHAIN=BLOCK_SNI
CHAIN6=BLOCK_SNI6
LOCK=/var/run/block-social-apply.lock

if [ -d "$LOCK" ]; then
  pid=$(cat "$LOCK/pid" 2>/dev/null)
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then :; else rm -rf "$LOCK"; fi
fi
i=0
while ! mkdir "$LOCK" 2>/dev/null; do
  i=$((i+1))
  [ "$i" -ge 30 ] && exit 0
  sleep 1
done
echo $$ > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT INT TERM

enabled=$(uci -q get block-social.main.enabled)
[ -z "$enabled" ] && enabled=1
if [ "$enabled" != "1" ]; then
  rm -f /tmp/dnsmasq.d/block-social.conf
  iptables -w 5 -D FORWARD -j $CHAIN 2>/dev/null
  ip6tables -w 5 -D FORWARD -j $CHAIN6 2>/dev/null
  iptables -w 5 -F $CHAIN 2>/dev/null
  ip6tables -w 5 -F $CHAIN6 2>/dev/null
  /etc/init.d/dnsmasq restart >/dev/null 2>&1
  exit 0
fi

sh "$DIR/dns.sh"

# flow offload bypasses iptables -> disable it
off=$(uci -q get firewall.@defaults[0].flow_offloading)
offh=$(uci -q get firewall.@defaults[0].flow_offloading_hw)
FW_RELOAD=0
if [ "$off" != "0" ] || [ "$offh" != "0" ]; then
  uci set firewall.@defaults[0].flow_offloading='0'
  uci set firewall.@defaults[0].flow_offloading_hw='0'
  uci commit firewall
  FW_RELOAD=1
fi

# make SNI rules survive firewall reload
if ! uci show firewall 2>/dev/null | grep -q "path='$DIR/firewall.sh'"; then
  uci add firewall include >/dev/null
  uci set firewall.@include[-1].type='script'
  uci set firewall.@include[-1].path="$DIR/firewall.sh"
  uci set firewall.@include[-1].reload='1'
  uci commit firewall
fi

if [ "$FW_RELOAD" = "1" ]; then
  /etc/init.d/firewall reload >/dev/null 2>&1
  i=0
  while ps 2>/dev/null | grep -q '[f]w3 reload'; do
    i=$((i+1))
    [ "$i" -ge 20 ] && break
    sleep 1
  done
else
  sh "$DIR/firewall.sh" >/dev/null 2>&1
fi
