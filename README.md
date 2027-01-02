## x-ui-pro (x-ui + nginx) modification of https://github.com/GFW4Fun/x-ui-pro for REALITY
- Auto Installation (lightweight)
- Auto SSL renewal / Daily reload Nginx X-ui
- Handle **REALITY** and **WebSocket** via **nginx**.
- Multi-user and config via port **443**
- Auto enabled subscriptions via port **443**
- Auto configured VLESS+Reality, VLESS+WebSocket, VLESS+XHTTP, Trojan+gRPC and Hysteria2 (UDP 443, salamander obfs)
- Nginx tuned for many clients and long gRPC sessions (connection limits, HTTP/2 streams, TLS session reuse, stream timeouts)
- Real client IP in nginx logs, no internal `:7443` in redirects
- **Custom Web Sub Page**
- Feature that allows the use of **custom client configurations for SING-BOX & CLASH META**
- **Local instance sub2sing-box**
- Auto configured Firewall
- More security and low detection with nginx
- Compatible with Cloudflare (only for WebSocket/GRPC)
- Random 150+ fake template!
- Linux Debian12/Ubuntu24!
  >
   **You need TWO domains or subdomains**
  1. For panel and WebSocket/GRPC/HttpUgrade/SplitHttp
  2. For REALITY destination
  >
  Get Free subdomains - https://scarce-hole-1e2.notion.site/14d1666462e48069818cf42553bfae1f?pvs=74
  
  
➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖

### Install X-UI-PRO

```
bash <(wget -qO- https://github.com/NikoMalik/x-ui-pro/raw/master/x-ui-pro.sh) -install yes -panel 1 -ONLY_CF_IP_ALLOW no
```
> 
> Do not change SubDomain for renew SSL❗ To move to a new subdomain use the patch below

**Install without Clash** (only for v2ray/xray/sing-box clients like Happ, OneXray, v2rayN, Hiddify)
```
bash <(wget -qO- https://github.com/NikoMalik/x-ui-pro/raw/master/x-ui-pro.sh) -install yes -clash no
```

| option | values |
|---|---|
| `-install` | `yes` install packages, needed on a clean server |
| `-subdomain` | panel domain, asked if not set |
| `-reality_domain` | REALITY domain, asked if not set |
| `-websub` | `0` modern sub page, `1` classic |
| `-clash` | `0` ru-bundle, `1` skrepysh, `2` full proxy except RU, `3` re-filter ECH, `no` skip Clash template |
| `-hysteria` | `y` default, add Hysteria2 inbound on UDP 443, `n` skip it |
| `-xui_version` | 3x-ui release, default `v3.13.5` (tested with this installer), `latest` for the newest |
| `-xray_version` | replace the xray bundled with 3x-ui, e.g. `v26.6.27` for sing-box clients: xray 26.9.8 and newer rejects REALITY from stock sing-box (`reality verification failed`), see [sing-box#4520](https://github.com/SagerNet/sing-box/issues/4520) |
| `-auto_domain` | `y` use `IP.cdn-one.org` domains |
| `-uninstall` | `yes` remove everything |


**Uninstall X-UI-PRO**:x:
```
sudo su -c "bash <(wget -qO- https://raw.githubusercontent.com/NikoMalik/x-ui-pro/master/x-ui-pro.sh) -uninstall yes"
```

**backup panel and nginx configs**:x:
```
sudo su -c "bash <(wget -qO- https://raw.githubusercontent.com/NikoMalik/x-ui-pro/master/backup.sh)"
```

### Hysteria2

Added by default as a 5th inbound, client `firstH` in the same subscription as the others (subId `first`)
- UDP 443, nginx only listens TCP 443 so there is no conflict, ufw opens `443/udp`
- TLS with the REALITY domain Let's Encrypt cert, SNI is the REALITY domain, ALPN `h3`
- salamander obfs with a random password, link address is the server IP
- needs a client with Hysteria2 support, xray based (OneXray, v2rayN) or sing-box based (sing-box, Hiddify, Karing)
- some mobile networks throttle UDP, then use REALITY or Trojan+gRPC

Skip it with `-hysteria n`

**Add or fix Hysteria2 on an existing install**
```
wget -qO patch_hysteria.sh https://raw.githubusercontent.com/NikoMalik/x-ui-pro/master/patch_hysteria.sh
sudo bash patch_hysteria.sh
```
- no Hysteria inbound yet: creates one on UDP 443 with client `firstH` in your existing subscription
- Hysteria inbound already there: keeps its port and clients (adds `firstH` only if it has none), sets REALITY domain cert and SNI, ALPN `h3`, server IP as link address, enables sniffing, adds salamander only if missing so current obfs passwords keep working
- options: `-email name` `-port 443` `-subid id` `-reality_domain domain`
- DB backup goes to `/root/patch_hysteria_backup_<date>.db`, clients re-import the subscription after it

### Move an existing install to a new panel or REALITY subdomain

Use it when a domain gets blocked or throttled. Issues certs for the new subdomains, replaces them in nginx, panel settings, inbounds, hosts and the web sub page, sets REALITY address to the server IP and fingerprint to chrome, adds stream `proxy_timeout` and fixes the certbot cron. Clients and keys stay, users only update the subscription. `-relay` and `-cfip` hosts keep their addresses. A backup is saved to `/root/patch_old_backup_<date>/`
```
wget -qO patch_old.sh https://raw.githubusercontent.com/NikoMalik/x-ui-pro/master/patch_old.sh
sudo bash patch_old.sh -subdomain new.example.com
sudo bash patch_old.sh -reality_domain r.example.com
sudo bash patch_old.sh -subdomain new.example.com -reality_domain r.example.com
```
- the new REALITY subdomain must point to the server IP with a grey cloud (DNS only), a Cloudflare address is refused
- the new panel subdomain can be grey or already behind Cloudflare, then **Always Use HTTPS** must be off so the cert check over port 80 passes
- `-old_domain` and `-old_reality` override the auto detected current domains

### Relay server in the users country

When the ISP blocks the main server IP, put a small VPS in the users country (local provider, not a big international one) that forwards TCP and UDP 443 to the main server. Nothing is decrypted on it, keys, certs and domains stay the same

On the relay (Debian/Ubuntu):
```
wget -qO relay_setup.sh https://raw.githubusercontent.com/NikoMalik/x-ui-pro/master/relay_setup.sh
sudo bash relay_setup.sh -target MAIN_SERVER_IP
```
`-target` takes the main server IP or the REALITY domain (grey cloud), a Cloudflare address is refused. `-udp n` skips UDP (no Hysteria2), `-uninstall y` removes the relay config

On the main server:
```
xui-tools relay add RELAY_IP
```
Users update the subscription and pick the `-relay` profiles. If the subscription domain itself is blocked for them, send one `-relay` link by hand first, then update the subscription through the VPN

Site and subscription through the relay: create a subdomain with an A record to the relay IP (grey cloud), then on the main server
```
xui-tools alias add m.example.com
```
It issues a cert for the name (the relay forwards port 80 to the main server for that), adds the name to the stream map and as a copy of the panel vhost. Users of that region open `https://m.example.com/` and use `https://m.example.com/<subPath>/<subId>` as subscription. `xui-tools alias remove m.example.com` undoes it

Relay through Cloudflare (off by default): the relay reaches the main server through Cloudflare instead of its IP, step by step in [RELAY-CLOUDFLARE.md](RELAY-CLOUDFLARE.md) (in Russian)

Country sites through the relay (off by default): some local apps report the foreign IP they see and it gets blocked, even the relay -> main link. This sends traffic to sites and IPs of chosen countries back out through the relay, so they see the relay IP. Clients do not change

On the relay:
```
wget -qO patch_geoexit.sh https://raw.githubusercontent.com/NikoMalik/x-ui-pro/master/patch_geoexit.sh
sudo bash patch_geoexit.sh relay -main_ip MAIN_SERVER_IP
```
It starts `xray-exit` on port 8443 (`-port`, REALITY with `-sni ya.ru`), opens it in ufw only for the main server IP and prints the command for the main server:
```
sudo bash patch_geoexit.sh main -relay_ip RELAY_IP -port 8443 -uuid ... -pbk ... -sid ... -sni ya.ru -countries ru -name ru
```
One relay per country: run it again with the Turkish relay and `-countries tr -name tr`, each `-name` is its own exit, the same `-name` replaces the old one

For each country it adds `geoip:<cc>`, `domain:<cc>`, `geosite:category-<cc>` / `category-gov-<cc>` when the geosite file has them (ru also gets `.su` and `.рф`) and a built in list of big local sites on foreign TLDs (ru: vk, yandex, ..., tr: trendyol, hepsiburada, sahibinden, ..., ua: ukr.net, meest). For ru and ir it also downloads a ready geosite: ru from [runetfreedom/russia-v2ray-rules-dat](https://github.com/runetfreedom/russia-v2ray-rules-dat) (about 100 MB, `ru-available-only-inside`, `category-gov-ru`, `category-bank-ru`, `category-retail-ru`, `category-ecommerce-ru`), ir from [Chocolate4U/Iran-v2ray-rules](https://github.com/Chocolate4U/Iran-v2ray-rules) (`ir`, `category-gov-ir`, `category-bank-ir`, `category-payment-ir`). `-nodat` skips the downloads. If a download fails, its categories are skipped until `list update`. I found no such ready lists for tr and ua. It sets routing `domainStrategy` to `IPIfNonMatch`, so domains on foreign TLDs hosted in that country also match. Undo with `main -remove -name ru` and `relay -remove`. It does not hide that the app runs under a VPN, for that exclude the app in the client

More domains and IPs, all on the main server, xray checks everything before it is applied and a bad entry changes nothing:
```
sudo bash patch_geoexit.sh list -name ru add example.com 203.0.113.0/24
sudo bash patch_geoexit.sh list -name ru del example.com
sudo bash patch_geoexit.sh list -name ru url add https://example.com/domains.txt
sudo bash patch_geoexit.sh list -name ru dat add site my /root/my-geosite.dat
sudo bash patch_geoexit.sh list -name ru add ext:my:some-category
sudo bash patch_geoexit.sh list -name ru rtf
sudo bash patch_geoexit.sh list -name ru show
```
- `add` takes a domain (with subdomains), an IP or CIDR, or xray syntax like `full:`, `regexp:`, `geosite:`, `geoip:`
- `url add` takes a text list, one domain or IP per line, `#` comments and hosts file lines `0.0.0.0 domain` are ok
- `dat add site|ip NAME PATH|URL` plugs in your own geosite or geoip file, then use its categories as `ext:NAME:category`
- `rtf` adds the runetfreedom geosite to an exit that was made with `-nodat` or without ru
- `update` downloads url lists and dat files again, add it to cron to keep them fresh, the script prints the line after `url add`, `dat add` or `rtf`:
  ```
  (crontab -l; echo '30 4 * * * bash /root/patch_geoexit.sh list -name ru update >/dev/null 2>&1') | crontab -
  ```

Your files live in `/etc/x-ui/geoexit/`, `<name>.list` can be edited by hand, then run `list -name ru apply`. x-ui restarts only when the rules change

Exit server for all other traffic (off by default): sites see the IP of a separate VPS, not the main server, so the main server IP stays known only to relays and does not end up in block lists. Put a cheap VPS next to the main server (same provider or country, +1-5 ms), run on it the same `relay -main_ip MAIN_SERVER_IP`, then on the main server the printed command with `-countries all -name exit`:
```
sudo bash patch_geoexit.sh main -relay_ip EXIT_IP -port 8443 -uuid ... -pbk ... -sid ... -sni ya.ru -countries all -name exit
```
Country exits still go first, blocked and private rules too, the rest goes to the exit server. If its IP gets blocked, set up a new VPS and run the same command with the new IP, clients, keys and relays do not change. `main -remove -name exit` sends the traffic back out of the main server

Several exit servers: add more with other names (`-countries all -name exit2`). xray checks each one through `https://www.gstatic.com/generate_204` twice a minute (`PROBE_URL=... sudo bash patch_geoexit.sh ...` to change) and sends new connections to the fastest working one. When all of them are down the traffic exits from the main server again, so users keep working. A dead exit is noticed in about 1-2 minutes, open connections do not move

### NixOS

Main server and relay as NixOS configs, installed on any VPS with nixos-anywhere, step by step in [nixos/README.md](nixos/README.md) (in Russian)

### Server tools

```
sudo wget -qO /usr/local/bin/xui-tools https://raw.githubusercontent.com/NikoMalik/x-ui-pro/master/xui-tools.sh
sudo chmod +x /usr/local/bin/xui-tools
xui-tools
```

| command | what it shows or does |
|---|---|
| `online [proto]` | who is connected now, inbound, IP, last activity, e.g. `online trojan` |
| `clients` | all clients, online or not, last online, traffic, known IPs |
| `history` | every client and IP ever seen, needs `snapshot` in cron, see `xui-tools` output |
| `top` / `watch` | live speed per client / live dashboard |
| `traffic` | all-time traffic per client |
| `conns` | open connections on :443 per IP |
| `health` | services, nginx config, cert days left, disk, memory |
| `cert [force]` | renew certs now, stops nginx for a few seconds |
| `dns [domains]` | AdGuard Home answer and lookup time |
| `site [name\|list\|undo\|dir\|zip]` | new fake cover site: random template, or your own folder or zip, with robots.txt, sitemap, favicon, 404 page, title from the domain and old file dates |
| `subpage [0\|1]` | reinstall the web sub page with current paths |
| `backup` | tar of db, nginx, certs to `/root/xui-backups`, keeps last 7 |
| `ban <ip>` / `unban <ip>` | block or unblock an IP with ufw, local and private IPs refused |
| `autoban [on\|off\|test]` | fail2ban bans IPs with 30+ 404/444 in 10 min for 1 day, VPN, subscription and panel paths plus Cloudflare ranges are ignored |
| `why <domain> [email]` | why a site does not open through the VPN |
| `relay add\|remove <ip>` | add `-relay` copies of every host with a relay server IP as address, for a forwarding server in the users country |
| `relay tunnel add\|remove <name>` | client for a relay that reaches this server through Cloudflare, prints the command for the relay |
| `cfip add\|remove <ip>` | add `-cfip` copies of the panel domain TLS hosts with a Cloudflare IP as address |
| `diag` | snapshot when the VPN breaks, ports, nginx workers, TLS checks |

Clients on WebSocket, XHTTP and Trojan go through nginx, so xray sees them as `127.0.0.1` and `online`/`history` do not list them yet. Use `top` to see their traffic

➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖➖
### Screenshots :wrench:🐧⚙️
>
**How to open custom web sub page?**
>
![](https://github.com/legiz-ru/x-ui-pro/blob/master/media/CustomWebSubHow2Open.png?raw=true)
>
**Main Page custom web sub**
>
![](https://github.com/legiz-ru/x-ui-pro/blob/master/media/CustomWebSub.png?raw=true)
>
**sub2sing-box section on custom web sub page**
>
![](https://github.com/legiz-ru/x-ui-pro/blob/master/media/CustomWebSubSingBox.png?raw=true)
>
**local instance sub2sing-box fork by legiz**
>
![](https://github.com/legiz-ru/x-ui-pro/blob/master/media/sub2sing.png?raw=true)
