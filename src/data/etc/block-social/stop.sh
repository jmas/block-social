#!/bin/sh
# block-social: remove blocking rules without changing the enabled flag
rm -f /tmp/dnsmasq.d/block-social.conf
while iptables -w 5 -D FORWARD -j BLOCK_SNI 2>/dev/null; do :; done
while ip6tables -w 5 -D FORWARD -j BLOCK_SNI6 2>/dev/null; do :; done
iptables -w 5 -F BLOCK_SNI 2>/dev/null
ip6tables -w 5 -F BLOCK_SNI6 2>/dev/null
/etc/init.d/dnsmasq restart >/dev/null 2>&1
