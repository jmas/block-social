#!/bin/sh
# block-social: rebuild SNI/QUIC firewall chains (called by fw3 include)
DIR=/etc/block-social
CHAIN=BLOCK_SNI
CHAIN6=BLOCK_SNI6

# DNS-only fallback if xt_string is not installed
iptables -w 5 -m string --help >/dev/null 2>&1 || exit 0

iptables -w 5 -N $CHAIN 2>/dev/null
iptables -w 5 -F $CHAIN
ip6tables -w 5 -N $CHAIN6 2>/dev/null
ip6tables -w 5 -F $CHAIN6

iptables -w 5 -A $CHAIN -p udp --dport 443 -j REJECT --reject-with icmp-port-unreachable
ip6tables -w 5 -A $CHAIN6 -p udp --dport 443 -j REJECT --reject-with icmp6-port-unreachable

add_sni() {
  iptables -w 5 -A $CHAIN -p tcp --dport 443 -i br-+ \
    -m connbytes --connbytes 0:8 --connbytes-dir original --connbytes-mode packets \
    -m string --string "$1" --algo bm --to 1500 \
    -j REJECT --reject-with tcp-reset
  ip6tables -w 5 -A $CHAIN6 -p tcp --dport 443 -i br-+ \
    -m connbytes --connbytes 0:8 --connbytes-dir original --connbytes-mode packets \
    -m string --string "$1" --algo bm --to 1500 \
    -j REJECT --reject-with tcp-reset
}

add_hex() {
  iptables -w 5 -A $CHAIN -p tcp --dport 443 -i br-+ \
    -m connbytes --connbytes 0:8 --connbytes-dir original --connbytes-mode packets \
    -m string --hex-string "$1" --algo bm --to 1500 \
    -j REJECT --reject-with tcp-reset
  ip6tables -w 5 -A $CHAIN6 -p tcp --dport 443 -i br-+ \
    -m connbytes --connbytes 0:8 --connbytes-dir original --connbytes-mode packets \
    -m string --hex-string "$1" --algo bm --to 1500 \
    -j REJECT --reject-with tcp-reset
}

[ -f "$DIR/sni.list" ] && while read -r d; do
  case "$d" in ''|'#'*) continue;; esac
  add_sni "$d"
done < "$DIR/sni.list"

[ -f "$DIR/custom-sni" ] && while read -r d; do
  case "$d" in ''|'#'*) continue;; esac
  add_sni "$d"
done < "$DIR/custom-sni"

[ -f "$DIR/sni.hex" ] && while read -r h; do
  case "$h" in ''|'#'*) continue;; esac
  add_hex "$h"
done < "$DIR/sni.hex"

iptables -w 5 -C FORWARD -j $CHAIN 2>/dev/null || iptables -I FORWARD 1 -j $CHAIN
ip6tables -w 5 -C FORWARD -j $CHAIN6 2>/dev/null || ip6tables -I FORWARD 1 -j $CHAIN6
