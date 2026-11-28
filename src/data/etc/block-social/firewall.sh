#!/bin/sh
# block-social: rebuild SNI/QUIC chains atomically via iptables-restore
DIR=/etc/block-social
CHAIN=BLOCK_SNI
CHAIN6=BLOCK_SNI6
TMP=/tmp/block-social-sni.rules
TMP6=/tmp/block-social-sni6.rules

iptables -m string --help >/dev/null 2>&1 || exit 0

{
  echo '*filter'
  echo ":$CHAIN - [0:0]"
  echo "-A $CHAIN -p udp --dport 443 -j REJECT --reject-with icmp-port-unreachable"
  [ -f "$DIR/sni.list" ] && grep -v '^#' "$DIR/sni.list" | grep . | while IFS= read -r d; do
    echo "-A $CHAIN -p tcp --dport 443 -i br-+ -m connbytes --connbytes 0:8 --connbytes-dir original --connbytes-mode packets -m string --string \"$d\" --algo bm --to 1500 -j REJECT --reject-with tcp-reset"
  done
  [ -f "$DIR/custom-sni" ] && grep -v '^#' "$DIR/custom-sni" | grep . | while IFS= read -r d; do
    echo "-A $CHAIN -p tcp --dport 443 -i br-+ -m connbytes --connbytes 0:8 --connbytes-dir original --connbytes-mode packets -m string --string \"$d\" --algo bm --to 1500 -j REJECT --reject-with tcp-reset"
  done
  [ -f "$DIR/sni.hex" ] && grep -v '^#' "$DIR/sni.hex" | grep . | while IFS= read -r h; do
    echo "-A $CHAIN -p tcp --dport 443 -i br-+ -m connbytes --connbytes 0:8 --connbytes-dir original --connbytes-mode packets -m string --hex-string \"$h\" --algo bm --to 1500 -j REJECT --reject-with tcp-reset"
  done
  echo 'COMMIT'
} > "$TMP"

{
  echo '*filter'
  echo ":$CHAIN6 - [0:0]"
  echo "-A $CHAIN6 -p udp --dport 443 -j REJECT --reject-with icmp6-port-unreachable"
  [ -f "$DIR/sni.list" ] && grep -v '^#' "$DIR/sni.list" | grep . | while IFS= read -r d; do
    echo "-A $CHAIN6 -p tcp --dport 443 -i br-+ -m connbytes --connbytes 0:8 --connbytes-dir original --connbytes-mode packets -m string --string \"$d\" --algo bm --to 1500 -j REJECT --reject-with tcp-reset"
  done
  [ -f "$DIR/custom-sni" ] && grep -v '^#' "$DIR/custom-sni" | grep . | while IFS= read -r d; do
    echo "-A $CHAIN6 -p tcp --dport 443 -i br-+ -m connbytes --connbytes 0:8 --connbytes-dir original --connbytes-mode packets -m string --string \"$d\" --algo bm --to 1500 -j REJECT --reject-with tcp-reset"
  done
  [ -f "$DIR/sni.hex" ] && grep -v '^#' "$DIR/sni.hex" | grep . | while IFS= read -r h; do
    echo "-A $CHAIN6 -p tcp --dport 443 -i br-+ -m connbytes --connbytes 0:8 --connbytes-dir original --connbytes-mode packets -m string --hex-string \"$h\" --algo bm --to 1500 -j REJECT --reject-with tcp-reset"
  done
  echo 'COMMIT'
} > "$TMP6"

iptables-restore -w 5 --noflush "$TMP"
ip6tables-restore -w 5 --noflush "$TMP6"

iptables -w 5 -C FORWARD -j $CHAIN 2>/dev/null || iptables -w 5 -I FORWARD 1 -j $CHAIN
ip6tables -w 5 -C FORWARD -j $CHAIN6 2>/dev/null || ip6tables -w 5 -I FORWARD 1 -j $CHAIN6

rm -f "$TMP" "$TMP6"
