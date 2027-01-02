# x-ui-pro на NixOS

То же, что делают `x-ui-pro.sh` и `relay_setup.sh`, только в виде конфигов NixOS. Ставится на любой VPS с любым Linux через [nixos-anywhere](https://github.com/nix-community/nixos-anywhere): он стирает диск и ставит NixOS по этому конфигу.

## Что внутри

| файл | что делает |
|---|---|
| `flake.nix` | две машины: `main` (сервер с панелью) и `relay` |
| `hosts/main.nix`, `hosts/relay.nix` | твои настройки: домены, ключ SSH, порт |
| `modules/common.nix` | общее: пользователь с sudo, SSH только по ключу, firewall, sysctl (bbr, буферы, conntrack) |
| `modules/main.nix` | 3x-ui, nginx (SNI на 443, сайт, панель), сертификаты Let's Encrypt, sub2sing-box, Hysteria2 |
| `modules/relay.nix` | relay: обычная пересылка через nginx или через Cloudflare |
| `xui-init.sh` | первый запуск: генерирует ключи, пути, порты, логин и пароль панели, создаёт inbound'ы как `x-ui-pro.sh` |
| `disk-config.nix` | разметка диска для nixos-anywhere |
| `pkgs/` | 3x-ui 3.13.5 и sub2sing-box из официальных релизов, `xui-tools` |

Секреты (ключи REALITY, UUID, пароль панели) в git не попадают: они создаются на сервере при первом запуске и живут только там.

## Чем отличается от Ubuntu-версии

- сертификаты выдаёт встроенный в NixOS ACME, лежат в `/var/lib/acme/<домен>/`, продлеваются сами, без остановки nginx
- firewall NixOS вместо ufw
- на домене REALITY только сайт-заглушка, без панели и подписки
- AdGuard Home не перенесён

## xui-tools на NixOS

Ставится сам вместе с конфигом `main`.

Работают так же, как на Ubuntu:

| команда | заметка |
|---|---|
| `online`, `clients`, `history`, `snapshot`, `top`, `watch`, `traffic`, `conns` | |
| `health` | показывает сертификаты из `/var/lib/acme` |
| `backup` | сохраняет ещё `/var/lib/acme` и `/var/lib/xui-pro` |
| `diag` | ошибки nginx берёт из журнала systemd |
| `site` | |
| `relay add\|remove`, `relay tunnel add\|remove`, `cfip add\|remove` | |
| `why`, `dns` | без AdGuard показывают только часть |

Не работают, и чем заменить:

| команда | вместо неё |
|---|---|
| `cert` | ничего не нужно, ACME продлевает сам. Принудительно: `sudo systemctl start acme-order-renew-<домен>` |
| `ban`, `unban` | правило в конфиге хоста, например `networking.firewall.extraCommands = "iptables -I nixos-fw -s 1.2.3.4 -j DROP";` и `switch` |
| `autoban` | не перенесён |
| `alias add\|remove` | опция `extraNames` в `hosts/main.nix` |
| `subpage` | страница подписки ставится при первом запуске |

## Что нужно

- на твоём компьютере Nix с flakes, подойдёт любой Linux или macOS. Поставить: https://nixos.org/download
- VPS с любым Linux, вход по SSH под **root по ключу**. Установщику нужна память: на VPS с 512 МБ RAM может не хватить
- два домена (A-записи на IP сервера), как для `x-ui-pro.sh`. На время первой установки лучше серое облако в Cloudflare

## Установка основного сервера

Команды для компьютера ниже в синтаксисе fish.

### 1. Склонировать репозиторий целиком

Flake лежит в `nixos/`, но берёт `xui-tools.sh` из корня репозитория, поэтому нужен весь репозиторий:
```fish
git clone https://github.com/NikoMalik/x-ui-pro
cd x-ui-pro/nixos
```

### 2. Заполнить `hosts/main.nix`

```nix
xui-pro.base = {
  user = "admin";
  sshPort = 2222;
  sshKeys = [ "ssh-ed25519 AAAA... твой публичный ключ" ];
};

services.xui-pro = {
  enable = true;
  domain = "panel.example.com";
  realityDomain = "r.example.com";
  hysteria = true;
  timeLocation = "UTC";
};
```
Твой публичный ключ: `cat ~/.ssh/id_ed25519.pub`.

Если у пользователей sing-box (sing-box, Hiddify, Karing) и REALITY пишет `reality verification failed`, добавь `singboxCompat = true;`: панель будет работать с xray 26.6.27, а не с версией из релиза 3x-ui. В xray 26.9.8 и новее REALITY не принимает подключения от обычного sing-box.

Остальные опции: `clash` (`"0"`-`"3"` или `"no"`), `websub` (`0` или `1`), `acmeEmail`, `extraNames` (ещё имена для сайта и подписки, например поддомен на relay).

### 3. Узнать имя диска

```fish
ssh root@SERVER_IP lsblk
```
Если диск называется `vda`, поменяй в `hosts/main.nix`:
```nix
disko.devices.disk.main.device = "/dev/vda";
```

### 4. Подготовить файл железа

nixos-anywhere сам опишет железо сервера в `hosts/main-hardware.nix`. Flake видит только файлы, которые есть в git, поэтому файл нужно создать и добавить заранее:
```fish
echo '{ }' > hosts/main-hardware.nix
git add hosts/main-hardware.nix
```

### 5. Установить

**Всё на диске сервера будет стёрто.**
```fish
nix run github:nix-community/nixos-anywhere -- \
  --flake .#main \
  --generate-hardware-config nixos-generate-config ./hosts/main-hardware.nix \
  --target-host root@SERVER_IP
```
Сервер перезагрузится в NixOS. После этого root по SSH больше не пустит, только твой пользователь на твоём порту.

### 6. Забрать логин и пароль панели

```fish
ssh -p SSH_PORT USER@SERVER_IP
```
`USER` и `SSH_PORT` это `user` и `sshPort` из `hosts/main.nix`.

на сервере:
```bash
sudo cat /var/lib/xui-pro/credentials
systemctl status x-ui nginx --no-pager
```
Первый запуск занимает минуту-две: сервер получает сертификаты и качает шаблон сайта. Если панель не открывается, посмотри:
```bash
journalctl -u xui-pro-init -u x-ui -b --no-pager | tail -50
systemctl list-units 'acme-*'
```

## Обновление конфига

Поменял что-то в `hosts/main.nix`:
```fish
env NIX_SSHOPTS="-p SSH_PORT" nix run nixpkgs#nixos-rebuild-ng -- switch --flake .#main --target-host USER@SERVER_IP --sudo
```

Обновить NixOS и пакеты:
```fish
nix flake update
```
затем та же команда `switch`.

Новая версия 3x-ui: поменяй `version` в `pkgs/3x-ui.nix`, а `hash` замени на вывод
```fish
nix store prefetch-file https://github.com/MHSanaei/3x-ui/releases/download/vНОВАЯ/x-ui-linux-amd64.tar.gz
```

## Relay

Заполни `hosts/relay.nix` и ставь так же, шаги 2-5, только с `relay` вместо `main`.

Обычный режим, пересылка на IP основного сервера:
```nix
services.xui-relay = {
  enable = true;
  target = "IP_ОСНОВНОГО_СЕРВЕРА";
  udp = true;
};
```

Режим через Cloudflare (по умолчанию выключен, подробно в [RELAY-CLOUDFLARE.md](../RELAY-CLOUDFLARE.md)):

1. на основном сервере `xui-tools relay tunnel add ru1`, она напечатает `-cf_domain`, `-cf_path` и `-cf_uuid`
2. в `hosts/relay.nix`:
   ```nix
   services.xui-relay = {
     enable = true;
     udp = true;
     cloudflare = {
       enable = true;
       domain = "panel.example.com";
       path = "/AbCdEf1234";
     };
   };
   ```
3. установить или обновить relay
4. на relay положить UUID в файл, чтобы он не попал в git:
   ```bash
   sudo install -d -m 700 /var/lib/xui-relay
   echo 'UUID_ИЗ_ШАГА_1' | sudo tee /var/lib/xui-relay/uuid
   sudo systemctl restart xray-relay
   journalctl -u xray-relay -f
   ```

На основном сервере, как и раньше: `xui-tools relay add RELAY_IP`.

### Сайты стран через relay

То же, что `patch_geoexit.sh relay` на Ubuntu (описание в основном README, раздел «Country sites through the relay»). В `hosts/relay.nix`:
```nix
services.xui-relay.geoExit = {
  enable = true;
  mainIp = "IP_ОСНОВНОГО_СЕРВЕРА";
};
```
Ещё есть `port` (по умолчанию 8443) и `sni` (по умолчанию `ya.ru`). Порт открывается только для `mainIp`. Ключи создаются на relay при первом запуске и лежат в `/var/lib/xray-exit`. Команда для основного сервера:
```
sudo cat /var/lib/xray-exit/main-command
```
Подставь вместо `RELAY_IP` адрес relay и запусти её на основном сервере. Для сервера выхода, через который идёт весь остальной трафик, замени в ней `-countries ru -name ru` на `-countries all -name exit`. На NixOS-основном скрипт запускается так же, через `sudo bash patch_geoexit.sh main ...`, команды `list` тоже работают. Только cron на NixOS по умолчанию нет, поэтому `list -name ru update` запускай руками или включи `services.cron.enable = true;`.

## Перенос со старого сервера

Конфиг ставит **новую** установку с новыми ключами и путями, пользователям придётся обновить подписку. Перенести старую базу `/etc/x-ui/x-ui.db` с клиентами нельзя простым копированием: пути панели и подписки в nginx берутся из первого запуска и не совпадут со старой базой.
