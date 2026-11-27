# block-social

Розширення для **GL.iNet GL-SFT1200 (Opal)** на OpenWrt 18.06 / `mips_siflower`, яке блокує:

- YouTube, TikTok, Facebook, Instagram;
- короткі відео та стріми (Likee, Kwai, Twitch, Kick, Yappy, BIGO…);
- меми/агрегатори (9GAG, iFunny, Imgur, BuzzFeed, LADbible, 4chan…);
- гемблінг і ставки (1xBet, Parimatch, Favbet, Pin-Up, Cosmolot, GGBet…);
- соцстрічки (X/Twitter, Reddit, Pinterest, Snapchat, Threads, VK/OK);
- 18+ (базовий список + AdGuard Family DNS);
- DoH / DoT / iCloud Private Relay.

Працює на двох рівнях:

1. **DNS** — `dnsmasq` віддає NXDOMAIN для доменів зі списку.
2. **TLS SNI + QUIC** — `iptables` ріже TLS-з’єднання за SNI навіть із закешованим IP;
   QUIC (UDP/443) блокується, щоб клієнт перейшов на TCP.

Є **LAN-сторінка керування**: `http://192.168.8.1:8080/cgi-bin/block`.

## Встановлення

Одна команда на роутері (потрібен інтернет):

```sh
curl -4 -fsSL https://raw.githubusercontent.com/jmas/block-social/main/install.sh | sh
```

Зафіксована версія:

```sh
curl -4 -fsSL https://raw.githubusercontent.com/jmas/block-social/main/install.sh | REF=v1.0.4 sh
```

Скрипт:

- завантажує `.ipk` та залежності (`kmod-ipt-filter`, `iptables-mod-filter`, `kmod-lib-textsearch`);
- звіряє SHA-256;
- ставить пакет;
- зберігає ваші списки й пароль при оновленні;
- вмикає автозапуск.

Після встановлення:

- **Web UI:** `http://192.168.8.1:8080/cgi-bin/block`
- **Логін:** `admin`
- **Пароль:** свій (новий випадковий) — на роутері:

```sh
cat /etc/block-social/webpass.txt
```

Пароль можна змінити на самій сторінці.

## Після оновлення прошивки

Розширення зберігається через `sysupgrade` backup:

- `/etc/block-social/` (списки, скрипти, `block-social.ipk`);
- `/etc/config/block-social`;
- `/etc/init.d/block-social`;
- `/etc/uci-defaults/99-block-social`;
- `/etc/rc.local` (self-heal: якщо `boot.sh` зник, ставить `block-social.ipk`).

Після оновлення:

1. Перевірте:
   ```sh
   block-social status
   ```
2. Якщо команда є і блокування увімкнене — нічого робити не треба.
3. Якщо ні — повторіть одну команду встановлення вище.

> Якщо робили **factory reset**, `/etc` очищується — тоді допоможе тільки команда встановлення.

## Керування

```sh
block-social status
block-social on
block-social off
block-social update          # перезастосувати списки
block-social family on|off   # AdGuard Family DNS (18+)
block-social harden on|off   # закрити WAN-порти, вимкнути GoodCloud/rtty
```

Списки:

```sh
/etc/block-social/blacklist     # DNS-домени (один на рядок)
/etc/block-social/sni.list      # вбудовані SNI-домени
/etc/block-social/custom-sni    # додані через Web UI
```

Після редагування:

```sh
block-social update
```

## Web UI

- статус: увімкнено/вимкнено, кількість доменів, DNS/SNI-правил, Family DNS;
- додати домен (з опцією `+ SNI`);
- редагувати весь DNS-список у textarea;
- увімкнути/вимкнути блокування;
- увімкнути/вимкнути Family DNS;
- топ доменів за SNI-пакетами;
- змінити пароль.

Сторінка слухає `8080` лише для LAN; WAN-порт закритий firewall-правилами.
Пароль зберігається як SHA-256, на POST є CSRF-токен.

> `+ SNI` додавайте лише для **унікальних** доменів. Для коротких/загальних
> (`x.com`, `t.co`, `stake.com`) SNI-підрядок може зачепити чужі сайти —
> такі домени блокуються лише на DNS-рівні (або точними hex-правилами).

## Як це переживає оновлення

- Пакет ставить `/lib/upgrade/keep.d/block-social` і дописує шляхи в `/etc/sysupgrade.conf`.
- `/etc/rc.local` містить self-heal:
  ```sh
  [ -x /etc/block-social/boot.sh ] || { [ -f /etc/block-social/block-social.ipk ] && opkg install --force-reinstall /etc/block-social/block-social.ipk >/dev/null 2>&1; }
  [ -x /etc/block-social/boot.sh ] && /etc/block-social/boot.sh >/dev/null 2>&1
  ```
- `boot.sh`:
  - ставить `kmod-ipt-filter`/`iptables-mod-filter` з `/etc/block-social/ipk/`, якщо `xt_string` немає;
  - відновлює `block.cgi`/`block-social`/init-лінк;
  - застосовує DNS + SNI.

## Вимоги та обмеження

- GL-SFT1200, OpenWrt 18.06, kernel `4.14.90`.
- Потрібен `xt_string` (`kmod-ipt-filter` + `iptables-mod-filter`). Без нього
  працює лише DNS-блокування.
- **Flow offloading вимикається** — інакше SNI-фільтр не бачить TLS-пакети.
  Швидкість на GL-SFT1200 ~150 Мбіт/с.
- VPN/проксі на клієнті обходить блокування — це обмеження будь-якого
  router-side фільтра.
- ECH: зараз для цих доменів не пропонується, тому SNI видно. Якщо сервіс
  увімкне ECH, SNI-фільтр перестане бачити домен.
- Після оновлення прошивки перевірте `block-social status`.

## Безпека

- У репозиторії **немає** паролів роутера, web-пароля чи токенів.
- Web-пароль генерується випадково на роутері під час встановлення.
- Сторінка LAN-only, Basic Auth + CSRF, пароль зберігається як SHA-256.
- `harden` (увімкнений за замовчуванням) видаляє legacy DMZ/5173 forward,
  закриває WAN-порти `22/53/80/443/445/8080/8443` (TCP) і
  `53/137-139/445` (UDP), вимикає GoodCloud і rtty.
- Не відкривайте `8080` на WAN.

## Збірка

```sh
./build.sh
```

`build.sh` збирає `dist/block-social.ipk` (формат tar.gz, як у GL-репозиторії),
копіює залежності в `dist/ipk/` і генерує `dist/SHA256SUMS`.

Структура:

```
src/control/      # control, postinst, prerm, conffiles
src/data/         # файли пакета
dist/             # готовий .ipk + залежності + SHA256SUMS
install.sh        # інсталятор з GitHub
build.sh          # збірка
```

## Ліцензія

MIT для коду розширення.

Залежності в `dist/ipk/` (`kmod-ipt-filter`, `kmod-lib-textsearch`,
`iptables-mod-filter`) — з репозиторію GL.iNet/OpenWrt і залишаються під
їхніми ліцензіями (GPL-2.0 та відповідні).
