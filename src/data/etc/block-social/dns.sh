#!/bin/sh
# block-social: apply DNS blocklist only (fast path for web UI saves)
DIR=/etc/block-social
CONF=/tmp/dnsmasq.d/block-social.conf
LOCK=/var/run/block-social-dns.lock

if [ -d "$LOCK" ]; then
  pid=$(cat "$LOCK/pid" 2>/dev/null)
  if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then :; else rm -rf "$LOCK"; fi
fi
i=0
while ! mkdir "$LOCK" 2>/dev/null; do
  i=$((i+1))
  [ "$i" -ge 20 ] && exit 0
  sleep 1
done
echo $$ > "$LOCK/pid"
trap 'rm -rf "$LOCK"' EXIT INT TERM

enabled=$(uci -q get block-social.main.enabled)
[ -z "$enabled" ] && enabled=1
if [ "$enabled" != "1" ]; then
  rm -f "$CONF"
  /etc/init.d/dnsmasq restart >/dev/null 2>&1
  exit 0
fi

mkdir -p /tmp/dnsmasq.d
{
  echo "# block-social DNS blocklist"
  awk '!/^#/ && NF {print "address=/" $1 "/"}' "$DIR/blacklist" 2>/dev/null
} > "$CONF"

cur=$(uci -q get dhcp.@dnsmasq[0].confdir)
[ "$cur" = "/tmp/dnsmasq.d" ] || {
  uci set dhcp.@dnsmasq[0].confdir='/tmp/dnsmasq.d'
  uci commit dhcp
}
if [ -n "$(uci -q get dhcp.@dnsmasq[0].serversfile)" ]; then
  uci -q delete dhcp.@dnsmasq[0].serversfile
  uci commit dhcp
fi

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

if uci -q show gl-dns.@dns[0] >/dev/null 2>&1; then
  uci set gl-dns.@dns[0].force_dns='1'
  uci commit gl-dns
  [ -x /etc/firewall.dns_order ] && sh /etc/firewall.dns_order >/dev/null 2>&1
fi

/etc/init.d/dnsmasq restart >/dev/null 2>&1
