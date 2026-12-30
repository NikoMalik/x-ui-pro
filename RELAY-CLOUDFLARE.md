# Relay через Cloudflare

По умолчанию выключено. Обычный relay пересылает трафик напрямую на IP основного сервера. В этом режиме relay ходит на основной сервер через Cloudflare.

Работает в обоих вариантах установки: скриптами на Debian/Ubuntu (`x-ui-pro.sh`, `relay_setup.sh`) и конфигами NixOS ([nixos/README.md](nixos/README.md)). Где шаги отличаются, ниже есть отдельные разделы для каждого варианта. Сервер и relay можно ставить по-разному, например основной на Ubuntu, а relay на NixOS.

## Что меняется

Обычный relay:
```
телефон -> relay -> IP основного сервера -> интернет
```
провайдер relay видит: местный сервер гонит много трафика на один зарубежный IP

Relay через Cloudflare:
```
телефон -> relay -> Cloudflare -> основной сервер -> интернет
```
провайдер relay видит: местный сервер ходит по HTTPS к Cloudflare, как обычные сайты. IP основного сервера в этой стране не видно

Что остаётся как было:
- у пользователей те же профили `-relay`, ключи и подписка, ничего переделывать не нужно
- работают REALITY, ws, trojan-gRPC, xhttp и Hysteria2
- сайты видят IP основного сервера, как и раньше

Минусы:
- Hysteria2 через такой relay медленнее: его UDP едет внутри TCP-туннеля
- пинг чуть выше, лишний участок через Cloudflare
- пользователи relay приходят на основной сервер с `127.0.0.1`, поэтому `xui-tools online` их не показывает. Трафик по каждому клиенту в панели и в `xui-tools traffic` считается как обычно
- бесплатный Cloudflare не рассчитан на много видео. При больших объёмах есть риск, что аккаунту ограничат доступ

## Что нужно

- основной сервер поставлен через `x-ui-pro.sh` или NixOS-конфигом `main`. На нём есть inbound xhttp, оба варианта создают его сами
- домен панели в Cloudflare с **оранжевым облаком** (Proxied), SSL/TLS в режиме **Full (strict)**
- relay: VPS в стране пользователей, с Debian/Ubuntu или под NixOS-конфиг `relay`
- на основном сервере есть `xui-tools`. В NixOS он ставится сам, на Ubuntu см. раздел Server tools в [README](README.md)

## Шаг 1. На основном сервере: клиент для туннеля

Одинаково для Ubuntu и NixOS.

```bash
xui-tools relay tunnel add ru1
```
`ru1` это любое имя для этого relay.

Команда:
- создаёт клиента `relay-ru1` в inbound xhttp
- добавляет в xray правило: этому клиенту можно ходить только на `127.0.0.1:80` и `127.0.0.1:443` основного сервера, то есть обратно в nginx и Hysteria2. Больше ничего на сервере он не видит
- перезапускает x-ui и печатает команду для relay

Если домен панели не за Cloudflare, будет предупреждение. Туннель заработает, но relay пойдёт на IP сервера напрямую, и смысла в этом режиме не будет.

Пример вывода:
```
on the relay run:
  sudo bash relay_setup.sh -cf_domain panel.example.com -cf_path /AbCdEf1234 -cf_uuid 5dc5a920-97cc-414a-b864-b0eb764a80c5
```

## Шаг 2. На relay

### Debian/Ubuntu

```bash
wget -qO relay_setup.sh https://raw.githubusercontent.com/NikoMalik/x-ui-pro/master/relay_setup.sh
sudo bash relay_setup.sh -cf_domain panel.example.com -cf_path /AbCdEf1234 -cf_uuid 5dc5a920-...
```
Вставь строку, которую напечатал шаг 1.

Скрипт:
- скачивает xray с GitHub и ставит сервис `xray-relay`
- принимает TCP 443, UDP 443 и TCP 80 и отправляет их через Cloudflare на основной сервер
- если раньше на relay стоял обычный режим через nginx, убирает его
- ставит те же настройки sysctl и ufw, что и обычный relay

`-udp n` выключит UDP, тогда Hysteria2 через relay работать не будет.

Xray ставится версии `v26.12.22`: с ней этот режим проверен. Другую версию можно задать через `-xray_version v26.x.x`, а `-xray_version latest` поставит самую новую.

### NixOS

1. в `nixos/hosts/relay.nix` возьми `domain` и `path` из строки шага 1, а `target` можно не указывать:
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
2. поставь relay через nixos-anywhere ([nixos/README.md](nixos/README.md)) или обнови уже установленный, на своём компьютере:
   ```fish
   env NIX_SSHOPTS="-p SSH_PORT" nix run nixpkgs#nixos-rebuild-ng -- switch --flake .#relay --target-host USER@RELAY_IP --sudo
   ```
3. UUID из шага 1 хранится в файле на relay, а не в конфиге, чтобы не попасть в git. На relay:
   ```bash
   sudo install -d -m 700 /var/lib/xui-relay
   echo 'UUID_ИЗ_ШАГА_1' | sudo tee /var/lib/xui-relay/uuid
   sudo systemctl restart xray-relay
   ```

Пока файла с UUID нет, сервис `xray-relay` не запускается. Это нормально, а не ошибка.

Xray берётся из nixpkgs той версии, что закреплена в `nixos/flake.lock`. Сейчас это `v26.12.22`, та же, что и в скрипте.

## Шаг 3. Профили для пользователей

Если `-relay` профилей ещё нет, на основном сервере:
```bash
xui-tools relay add RELAY_IP
```
Если они уже есть с прошлого relay на этом IP, ничего делать не нужно.

## Проверка

Одинаково для Ubuntu и NixOS, сервис называется `xray-relay` в обоих вариантах.

На relay:
```bash
systemctl status xray-relay --no-pager
journalctl -u xray-relay -f
```
При подключении пользователя должны появляться строки `accepted ... [in-443 >> main]`.

На основном сервере:
```bash
xui-tools traffic
```
у `relay-ru1` должен расти трафик.

## Вернуть обычный режим

На relay с Debian/Ubuntu:
```bash
sudo bash relay_setup.sh -target MAIN_SERVER_IP
```
Скрипт выключит `xray-relay` и поставит пересылку через nginx.

На relay с NixOS: в `nixos/hosts/relay.nix` поставь `cloudflare.enable = false` и `target = "MAIN_SERVER_IP"`, потом сделай `switch`, как в шаге 2.

На основном сервере, когда туннель больше не нужен:
```bash
xui-tools relay tunnel remove ru1
```

## Если не работает

- `xray-relay` не запускается: `journalctl -u xray-relay -n 50`
- на NixOS `xray-relay` даже не пробует стартовать: нет файла `/var/lib/xui-relay/uuid`, см. шаг 2
- в логе relay `connection refused` или `timeout` до Cloudflare: Cloudflare недоступен из сети relay. Попробуй другой хостинг для relay
- на основном сервере у `relay-ru1` нет трафика: проверь, что домен панели с оранжевым облаком и что сам xhttp через Cloudflare работает у обычного клиента
- откат на основном сервере: команда `undo`, которую напечатал шаг 1
