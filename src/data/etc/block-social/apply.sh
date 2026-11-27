#!/bin/sh
# block-social: apply DNS blocklist + SNI/QUIC firewall rules
DIR=/etc/block-social
CONF=/tmp/dnsmasq.d/block-social.conf
CHAIN=BLOCK_SNI
CHAIN6=BLOCK_SNI6

enabled=$(uci -q get block-social.main.enabled)
[ -z "$enabled" ] && enabled=1

if [ "$enabled" != "1" ]; then
  rm -f "$CONF"
  iptables -w 5 -D FORWARD -j $CHAIN 2>/dev/null
  ip6tables -w 5 -D FORWARD -j $CHAIN6 2>/dev/null
  iptables -w 5 -F $CHAIN 2>/dev/null
  ip6tables -w 5 -F $CHAIN6 2>/dev/null
  /etc/init.d/dnsmasq restart >/dev/null 2>&1
  exit 0
fi

mkdir -p /tmp/dnsmasq.d
{
  echo "# block-social DNS blocklist"
  awk '!/^#/ && NF {print "address=/" $1 "/"}' "$DIR/blacklist" 2>/dev/null
} > "$CONF"

# dnsmasq must include our confdir
cur=$(uci -q get dhcp.@dnsmasq[0].confdir)
[ "$cur" = "/tmp/dnsmasq.d" ] || {
  uci set dhcp.@dnsmasq[0].confdir='/tmp/dnsmasq.d'
  uci commit dhcp
}
# drop stale adblock setting
if [ -n "$(uci -q get dhcp.@dnsmasq[0].serversfile)" ]; then
  uci -q delete dhcp.@dnsmasq[0].serversfile
  uci commit dhcp
fi

# family-safe upstream
fam=$(uci -q get block-social.main.family_dns)
if [ "$fam" = "1" ]; then
  uci set dhcp.@dnsmasq[0].noresolv='1'
  uci -q delete dhcp.@dnsmasq[0].server
  uci add_list dhcp.@dnsmasq[0].server='94.140.14.15'
  uci add_list dhcp.@dnsmasq[0].server='94.140.15.16'
else
  uci set dhcp.@dnsmasq[0].noresolv='0'
  uci -q delete dhcp.@dnsmasq[0].server
fi
uci commit dhcp

# force all LAN clients to use router DNS
if uci -q show gl-dns.@dns[0] >/dev/null 2>&1; then
  uci set gl-dns.@dns[0].force_dns='1'
  uci commit gl-dns
  [ -x /etc/firewall.dns_order ] && sh /etc/firewall.dns_order >/dev/null 2>&1
fi

# flow offload bypasses iptables -> disable it
off=$(uci -q get firewall.@defaults[0].flow_offloading)
offh=$(uci -q get firewall.@defaults[0].flow_offloading_hw)
if [ "$off" != "0" ] || [ "$offh" != "0" ]; then
  uci set firewall.@defaults[0].flow_offloading='0'
  uci set firewall.@defaults[0].flow_offloading_hw='0'
  uci commit firewall
fi

# make SNI rules survive firewall reload
if ! uci show firewall 2>/dev/null | grep -q "path='$DIR/firewall.sh'"; then
  uci add firewall include >/dev/null
  uci set firewall.@include[-1].type='script'
  uci set firewall.@include[-1].path="$DIR/firewall.sh"
  uci set firewall.@include[-1].reload='1'
  uci commit firewall
fi

/etc/init.d/dnsmasq restart >/dev/null 2>&1
/etc/init.d/firewall reload >/dev/null 2>&1
