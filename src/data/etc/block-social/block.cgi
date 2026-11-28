#!/bin/sh
# Block Social - LAN admin page (uhttpd CGI)
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH

PASSFILE=/etc/block-social/webpass
CSRFILE=/etc/block-social/csrf
LIST=/etc/block-social/blacklist
CUSTOM_SNI=/etc/block-social/custom-sni
SNI_LIST=/etc/block-social/sni.list
TOOL=/etc/block-social/block-social

http_401() {
  printf 'Status: 401 Unauthorized\r\n'
  printf 'WWW-Authenticate: Basic realm="Block Social"\r\n'
  printf 'Content-Type: text/html; charset=utf-8\r\n\r\n'
  printf '<!doctype html><meta charset="utf-8"><h1>401 Unauthorized</h1>'
  exit 0
}

http_403() {
  printf 'Status: 403 Forbidden\r\n'
  printf 'Content-Type: text/html; charset=utf-8\r\n\r\n'
  printf '<!doctype html><meta charset="utf-8"><h1>403 Forbidden</h1><p>CSRF token expired. Reload the page and try again.</p>'
  exit 0
}

# --- auth ---
AUTH="${HTTP_AUTHORIZATION:-}"
[ -n "$AUTH" ] || http_401
CREDS=$(printf '%s' "${AUTH#Basic }" | openssl base64 -d -A 2>/dev/null)
AUSER=${CREDS%%:*}
APASS=${CREDS#*:}
[ "$AUSER" = "admin" ] || http_401
AHASH=$(printf '%s' "$APASS" | sha256sum | cut -d' ' -f1)
[ -f "$PASSFILE" ] && [ "$AHASH" = "$(cat "$PASSFILE" 2>/dev/null)" ] || http_401

# --- csrf ---
[ -f "$CSRFILE" ] || openssl rand -hex 16 > "$CSRFILE"
TOKEN=$(cat "$CSRFILE")

getq() {
  printf '%s' "$QUERY_STRING" | tr '&' '\n' | sed -n "s/^$1=//p" | head -1
}
ACTION=$(getq action)
CSRF_IN=$(getq csrf)

read_body() {
  LEN="${CONTENT_LENGTH:-0}"
  case "$LEN" in ''|*[!0-9]*) LEN=0 ;; esac
  [ "$LEN" -gt 0 ] && head -c "$LEN"
}

urldecode() {
  printf '%b' "$(printf '%s' "$1" | sed 's/+/ /g; s/%/\\x/g')"
}

valid_domain() {
  printf '%s' "$1" | grep -Eq '^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$' && [ ${#1} -le 100 ]
}

MSG=""
BODY=""
[ "$REQUEST_METHOD" = "POST" ] && BODY=$(read_body)

if [ "$REQUEST_METHOD" = "POST" ]; then
  [ -n "$CSRF_IN" ] && [ "$CSRF_IN" = "$TOKEN" ] || http_403
fi

# state-changing actions only via POST
if [ "$REQUEST_METHOD" != "POST" ]; then
  case "$ACTION" in
    on|off|family_on|family_off|add|del|save|pass) ACTION="" ;;
  esac
fi

case "$ACTION" in
  on)
    $TOOL on >/dev/null 2>&1
    MSG="Блокування увімкнено."
    ;;
  off)
    $TOOL off >/dev/null 2>&1
    MSG="Блокування вимкнено."
    ;;
  family_on)
    $TOOL family on >/dev/null 2>&1
    MSG="Family DNS (18+) увімкнено."
    ;;
  family_off)
    $TOOL family off >/dev/null 2>&1
    MSG="Family DNS (18+) вимкнено."
    ;;
  add)
    DOMAIN=$(printf '%s' "$BODY" | tr '&' '\n' | sed -n 's/^domain=//p' | head -1)
    DOMAIN=$(urldecode "$DOMAIN" | tr 'A-Z' 'a-z')
    SNI=$(printf '%s' "$BODY" | tr '&' '\n' | sed -n 's/^sni=//p' | head -1)
    if valid_domain "$DOMAIN"; then
      grep -qx "$DOMAIN" "$LIST" 2>/dev/null || printf '%s\n' "$DOMAIN" >> "$LIST"
      if [ "$SNI" = "1" ] && valid_domain "$DOMAIN"; then
        grep -qx "$DOMAIN" "$CUSTOM_SNI" 2>/dev/null || printf '%s\n' "$DOMAIN" >> "$CUSTOM_SNI"
      fi
      $TOOL update >/dev/null 2>&1
      MSG="Додано: $DOMAIN"
    else
      MSG="Помилка: некоректний домен."
    fi
    ;;
  del)
    DOMAIN=$(printf '%s' "$BODY" | tr '&' '\n' | sed -n 's/^domain=//p' | head -1)
    DOMAIN=$(urldecode "$DOMAIN" | tr 'A-Z' 'a-z')
    if valid_domain "$DOMAIN"; then
      if grep -qx "$DOMAIN" "$LIST" 2>/dev/null; then
        grep -v -x "$DOMAIN" "$LIST" > "$LIST.tmp" 2>/dev/null
        mv "$LIST.tmp" "$LIST"
      fi
      if [ -f "$CUSTOM_SNI" ] && grep -qx "$DOMAIN" "$CUSTOM_SNI" 2>/dev/null; then
        grep -v -x "$DOMAIN" "$CUSTOM_SNI" > "$CUSTOM_SNI.tmp" 2>/dev/null
        mv "$CUSTOM_SNI.tmp" "$CUSTOM_SNI"
      fi
      $TOOL update >/dev/null 2>&1
      MSG="Видалено: $DOMAIN"
    else
      MSG="Помилка: некоректний домен."
    fi
    ;;
  save)
    CONTENT_ENC=${BODY#content=}
    NEW=$(urldecode "$CONTENT_ENC" | tr -d '\r')
    BAD=""
    OLDIFS=$IFS
    IFS='
'
    for line in $NEW; do
      case "$line" in ''|'#'*) continue;; esac
      line=$(printf '%s' "$line" | sed 's/[[:space:]]*$//')
      [ -z "$line" ] && continue
      if ! valid_domain "$line"; then
        BAD="$line"
        break
      fi
    done
    IFS=$OLDIFS
    if [ -z "$(printf '%s\n' "$NEW" | grep -v '^#' | grep .)" ]; then
      MSG="Помилка: список порожній — зміни не збережено."
    elif [ -n "$BAD" ]; then
      MSG="Помилка: некоректний рядок: $BAD (домени — малими літерами, без http://)"
    else
      cp "$LIST" "$LIST.old"
      printf '%s\n' "$NEW" > "$LIST.tmp" && mv "$LIST.tmp" "$LIST"
      chmod 600 "$LIST"
      grep -v '^#' "$LIST.old" 2>/dev/null | grep . > /tmp/bs-old.$$
      grep -v '^#' "$LIST" 2>/dev/null | grep . > /tmp/bs-new.$$
      grep -vxFf /tmp/bs-new.$$ /tmp/bs-old.$$ > /tmp/bs-removed.$$
      SNI_CHANGED=0
      for f in "$SNI_LIST" "$CUSTOM_SNI"; do
        [ -f "$f" ] || continue
        cp "$f" "$f.old"
        grep -vxFf /tmp/bs-removed.$$ "$f.old" > "$f.tmp"
        mv "$f.tmp" "$f"
        cmp -s "$f" "$f.old" || SNI_CHANGED=1
        rm -f "$f.old"
      done
      rm -f /tmp/bs-old.$$ /tmp/bs-new.$$ /tmp/bs-removed.$$ "$LIST.old"
      if [ "$(uci -q get block-social.main.enabled)" != "1" ]; then
        MSG="Список збережено. Блокування вимкнено — натисніть «Увімкнути»."
      elif [ "$SNI_CHANGED" = "1" ]; then
        $TOOL update >/dev/null 2>&1
        MSG="Список і SNI оновлено."
      else
        $TOOL update-dns >/dev/null 2>&1
        MSG="Список збережено та застосовано."
      fi
    fi
    ;;
  pass)
    P1=$(printf '%s' "$BODY" | tr '&' '\n' | sed -n 's/^p1=//p' | head -1)
    P2=$(printf '%s' "$BODY" | tr '&' '\n' | sed -n 's/^p2=//p' | head -1)
    P1=$(urldecode "$P1")
    P2=$(urldecode "$P2")
    if [ ${#P1} -ge 8 ] && [ "$P1" = "$P2" ]; then
      printf '%s' "$P1" | sha256sum | cut -d' ' -f1 > "$PASSFILE"
      chmod 600 "$PASSFILE"
      MSG="Пароль змінено. Оновіть сторінку та введіть новий пароль."
    else
      MSG="Помилка: пароль має бути не коротшим за 8 символів і збігатися."
    fi
    ;;
esac

# --- status ---
ON="ВИМКНЕНО"
if [ "$(uci -q get block-social.main.enabled)" = "1" ] && \
   [ -s /tmp/dnsmasq.d/block-social.conf ]; then
  ON="УВІМКНЕНО"
fi
DNSCOUNT=$(grep -c '^address=/' /tmp/dnsmasq.d/block-social.conf 2>/dev/null)
SNICOUNT=$(iptables -w 5 -S BLOCK_SNI 2>/dev/null | grep -c '^-A')
DOMCOUNT=$(grep -c -v '^#' "$LIST" 2>/dev/null)
FAMILY="вимкнено"
if [ "$(uci -q get block-social.main.family_dns)" = "1" ]; then
  FAMILY="AdGuard Family (18+)"
fi

HITS=$(iptables -w 5 -L BLOCK_SNI -vn 2>/dev/null | awk '$1+0>0 && /STRING match/ {line=$0; sub(/.*STRING match  "/,"",line); sub(/".*/,"",line); if(line!="") print $1"|"line}' | sort -rn | head -15)
if [ -z "$HITS" ]; then
  HITS_HTML='<tr><td colspan="2" class="muted">Ще немає збігів (лічильники скидаються після застосування списку).</td></tr>'
else
  HITS_HTML=$(printf '%s\n' "$HITS" | while IFS='|' read -r n d; do
    printf '<tr><td>%s</td><td class="num">%s</td></tr>\n' "$d" "$n"
  done)
fi

LIST_HTML=$(sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g' "$LIST" 2>/dev/null)
MSG_HTML=$(printf '%s' "$MSG" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')

if [ "$ON" = "УВІМКНЕНО" ]; then
  TOGGLE_ACTION="off"; TOGGLE_LABEL="Вимкнути блокування"; TOGGLE_CLASS="danger"
  BADGE_CLASS="on"
else
  TOGGLE_ACTION="on"; TOGGLE_LABEL="Увімкнути блокування"; TOGGLE_CLASS="ok"
  BADGE_CLASS="off"
fi
if [ "$FAMILY" != "вимкнено" ]; then
  FAM_ACTION="family_off"; FAM_LABEL="Вимкнути Family DNS"
else
  FAM_ACTION="family_on"; FAM_LABEL="Увімкнути Family DNS"
fi

printf 'Content-Type: text/html; charset=utf-8\r\n'
printf 'Cache-Control: no-store\r\n'
printf '\r\n'
cat <<EOF
<!doctype html>
<html lang="uk"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Block Social — керування</title>
<style>
:root{color-scheme:dark}
*{box-sizing:border-box}
body{margin:0;background:#0f1115;color:#e7e9ee;font:15px/1.45 system-ui,-apple-system,Segoe UI,Roboto,sans-serif}
.wrap{max-width:980px;margin:0 auto;padding:24px 16px 60px}
h1{font-size:22px;margin:0 0 4px}
.sub{color:#8b93a7;margin:0 0 20px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:12px;margin:14px 0 22px}
.card{background:#171a21;border:1px solid #262b36;border-radius:12px;padding:14px}
.card .k{color:#8b93a7;font-size:12px;text-transform:uppercase;letter-spacing:.04em}
.card .v{font-size:20px;font-weight:650;margin-top:4px}
.badge{display:inline-block;padding:2px 8px;border-radius:999px;font-size:12px;font-weight:700}
.badge.on{background:#12351f;color:#5ee08a;border:1px solid #1f6b3a}
.badge.off{background:#3a1517;color:#ff8b8b;border:1px solid #6b2529}
.panel{background:#171a21;border:1px solid #262b36;border-radius:12px;padding:16px;margin:14px 0}
.panel h2{font-size:15px;margin:0 0 12px;color:#cfd4e1}
.row{display:flex;flex-wrap:wrap;gap:10px;align-items:center}
input[type=text],input[type=password],textarea{background:#0f1115;border:1px solid #2f3644;color:#e7e9ee;border-radius:8px;padding:9px 10px;font:inherit}
input[type=text],input[type=password]{min-width:220px}
textarea{width:100%;min-height:360px;font:13px/1.45 ui-monospace,SFMono-Regular,Menlo,monospace;white-space:pre;tab-size:2}
button{background:#2b6cff;color:#fff;border:0;border-radius:8px;padding:9px 14px;font:inherit;font-weight:600;cursor:pointer}
button:hover{filter:brightness(1.1)}
button.danger{background:#c23b45}
button.ok{background:#1f8f4e}
button.ghost{background:#252b37;color:#cfd4e1}
label.chk{display:inline-flex;gap:6px;align-items:center;color:#aab2c4;font-size:13px}
table{width:100%;border-collapse:collapse}
th,td{text-align:left;padding:7px 8px;border-bottom:1px solid #232937}
th{color:#8b93a7;font-size:12px;text-transform:uppercase}
td.num{text-align:right;font-variant-numeric:tabular-nums;color:#9fe3b5}
.muted{color:#8b93a7}
.msg{background:#13233d;border:1px solid #24477e;border-radius:10px;padding:10px 12px;margin:12px 0}
.note{color:#8b93a7;font-size:13px;margin-top:8px}
code{background:#0f1115;border:1px solid #262b36;border-radius:5px;padding:1px 5px}
</style>
</head><body><div class="wrap">
<h1>Block Social</h1>
<p class="sub">Керування блокуванням YouTube / TikTok / Facebook / Instagram, коротких відео, мемів, гемблінгу та 18+</p>

<div class="grid">
  <div class="card"><div class="k">Стан</div><div class="v"><span class="badge $BADGE_CLASS">$ON</span></div></div>
  <div class="card"><div class="k">Доменів у списку</div><div class="v">$DOMCOUNT</div></div>
  <div class="card"><div class="k">DNS-правил</div><div class="v">$DNSCOUNT</div></div>
  <div class="card"><div class="k">SNI-правил</div><div class="v">$SNICOUNT</div></div>
  <div class="card"><div class="k">Family DNS</div><div class="v" style="font-size:15px">$FAMILY</div></div>
</div>

${MSG:+<div class="msg">$MSG_HTML</div>}

<div class="panel">
  <h2>Керування</h2>
  <div class="row">
    <form method="post" action="/cgi-bin/block?action=$TOGGLE_ACTION&csrf=$TOKEN">
      <button class="$TOGGLE_CLASS">$TOGGLE_LABEL</button>
    </form>
    <form method="post" action="/cgi-bin/block?action=$FAM_ACTION&csrf=$TOKEN">
      <button class="ghost">$FAM_LABEL</button>
    </form>
  </div>
  <p class="note">«Вимкнути» прибирає і DNS, і SNI-правила. Family DNS — окремий upstream-фільтр AdGuard Family для 18+.</p>
</div>

<div class="panel">
  <h2>Додати домен</h2>
  <form method="post" action="/cgi-bin/block?action=add&csrf=$TOKEN">
    <div class="row">
      <input type="text" name="domain" placeholder="example.com" required>
      <label class="chk"><input type="checkbox" name="sni" value="1"> + SNI (тільки для унікальних доменів)</label>
      <button>Додати</button>
    </div>
  </form>
  <p class="note">Додається у DNS-список. SNI-опція блокує і закешовані IP, але для коротких/загальних доменів (x.com, t.co, stake.com) може зачепити чужі сайти — краще без неї.</p>
</div>

<div class="panel">
  <h2>Список доменів (DNS)</h2>
  <form method="post" action="/cgi-bin/block?action=save&csrf=$TOKEN">
    <textarea name="content" spellcheck="false">$LIST_HTML</textarea>
    <div class="row" style="margin-top:10px">
      <button>Зберегти та застосувати</button>
      <span class="note">Рядки з <code>#</code> — коментарі. Один домен на рядок, без <code>http://</code>.</span>
      <p class="note">При видаленні домену він також знімається зі SNI-списку (якщо був там). Якщо сайт усе ще блокується — перевірте <code>sni.list</code> або натисніть «Вимкнути блокування».</p>
    </div>
  </form>
</div>

<div class="panel">
  <h2>Хто найчастіше стукає (SNI, пакети)</h2>
  <table><thead><tr><th>Домен</th><th style="text-align:right">Пакети</th></tr></thead>
  <tbody>$HITS_HTML</tbody></table>
  <p class="note">Лічильники скидаються після кожного застосування списку або перезавантаження firewall.</p>
</div>

<div class="panel">
  <h2>Змінити пароль</h2>
  <form method="post" action="/cgi-bin/block?action=pass&csrf=$TOKEN">
    <div class="row">
      <input type="password" name="p1" placeholder="Новий пароль" autocomplete="new-password">
      <input type="password" name="p2" placeholder="Повторіть" autocomplete="new-password">
      <button class="ghost">Змінити</button>
    </div>
  </form>
  <p class="note">Логін: <code>admin</code>. Сторінка доступна лише з LAN; пароль зберігається як SHA-256.</p>
</div>

<p class="note">Сторінка: <code>http://192.168.8.1:8080/cgi-bin/block</code></p>
</div></body></html>
EOF
