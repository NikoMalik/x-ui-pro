#!/bin/bash
[[ $EUID -ne 0 ]] && echo "Run as root: sudo bash $0 -target <main-ip-or-domain>" && exit 1
msg_ok() { echo -e "\e[1;42m $1 \e[0m";}
msg_err() { echo -e "\e[1;41m $1 \e[0m";}
msg_inf() { echo -e "\e[1;34m$1\e[0m";}

NGX="${NGX:-/etc/nginx}"
target=""
udp="y"
uninstall="n"

while [ "$#" -gt 0 ]; do
  case "$1" in
    -target) target="$2"; shift 2;;
    -udp) udp="$2"; shift 2;;
    -cf_domain) cf_domain="$2"; shift 2;;
    -cf_path) cf_path="$2"; shift 2;;
    -cf_uuid) cf_uuid="$2"; shift 2;;
    -xray_version) xray_version="$2"; shift 2;;
    -uninstall) uninstall="$2"; shift 2;;
    *) shift 1;;
  esac
done

if [[ "$uninstall" == *y* ]]; then
	systemctl disable --now xray-relay 2>/dev/null
	rm -f /etc/systemd/system/xray-relay.service /usr/local/etc/xray-relay.json
	rm -f "$NGX/stream-enabled/relay.conf"
	command -v nginx >/dev/null && nginx -t && systemctl reload nginx
	msg_ok "Relay removed"
	exit 0
fi

relay_sysctl() {
	cat > /etc/sysctl.d/90-relay.conf <<'EOF'
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.ipv4.tcp_mtu_probing = 1
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_notsent_lowat = 131072
net.core.rmem_max = 67108864
net.core.wmem_max = 67108864
net.ipv4.tcp_rmem = 4096 131072 67108864
net.ipv4.tcp_wmem = 4096 16384 67108864
net.core.somaxconn = 65535
net.ipv4.tcp_max_syn_backlog = 16384
net.ipv4.ip_local_port_range = 10240 65535
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_fin_timeout = 15
EOF
	modprobe nf_conntrack 2>/dev/null && echo nf_conntrack > /etc/modules-load.d/conntrack.conf
	cat > /etc/sysctl.d/91-relay-conntrack.conf <<'EOF'
net.netfilter.nf_conntrack_max = 262144
net.netfilter.nf_conntrack_tcp_timeout_established = 7200
EOF
	sysctl --system >/dev/null 2>&1
}

relay_ufw() {
	ufw allow 22/tcp >/dev/null
	ufw allow 80/tcp >/dev/null
	ufw allow 443/tcp >/dev/null
	[[ "$udp" == *y* ]] && ufw allow 443/udp >/dev/null
	ufw --force enable >/dev/null
}

if [[ -n "$cf_domain$cf_path$cf_uuid" ]]; then
	[[ "$cf_domain" =~ ^[A-Za-z0-9.-]+$ && "$cf_path" =~ ^/[A-Za-z0-9/_-]*$ && "$cf_uuid" =~ ^[0-9a-f-]{36}$ ]] \
		|| { msg_err "need -cf_domain -cf_path -cf_uuid, copy the line printed by 'xui-tools relay tunnel add' on the main server"; exit 1; }
	case "$(uname -m)" in
		x86_64|amd64) zip=Xray-linux-64.zip ;;
		aarch64|arm64) zip=Xray-linux-arm64-v8a.zip ;;
		*) msg_err "unsupported CPU $(uname -m)"; exit 1 ;;
	esac
	export DEBIAN_FRONTEND=noninteractive
	apt-get update -q
	apt-get install -y -q curl unzip ufw
	tmp=$(mktemp -d)
	curl -fsSL "https://github.com/XTLS/Xray-core/releases/$([[ "$xray_version" == latest ]] && echo latest/download || echo "download/$xray_version")/$zip" -o "$tmp/x.zip" && unzip -qo "$tmp/x.zip" xray -d "$tmp" \
		|| { msg_err "xray download failed"; rm -rf "$tmp"; exit 1; }
	install -m 755 "$tmp/xray" /usr/local/bin/xray
	rm -rf "$tmp"
	if [[ -f "$NGX/stream-enabled/relay.conf" ]]; then
		rm -f "$NGX/stream-enabled/relay.conf"
		nginx -t >/dev/null 2>&1 && systemctl restart nginx
	fi
	mkdir -p /usr/local/etc
	nets="tcp"
	[[ "$udp" == *y* ]] && nets="tcp,udp"
	cat > /usr/local/etc/xray-relay.json <<EOF
{
  "log": {"loglevel": "warning"},
  "inbounds": [
    {"tag": "in-443", "listen": "0.0.0.0", "port": 443, "protocol": "tunnel",
     "settings": {"rewriteAddress": "127.0.0.1", "rewritePort": 443, "allowedNetwork": "$nets"}},
    {"tag": "in-80", "listen": "0.0.0.0", "port": 80, "protocol": "tunnel",
     "settings": {"rewriteAddress": "127.0.0.1", "rewritePort": 80, "allowedNetwork": "tcp"}}
  ],
  "outbounds": [
    {"tag": "main", "protocol": "vless",
     "settings": {"address": "$cf_domain", "port": 443, "id": "$cf_uuid", "encryption": "none"},
     "streamSettings": {"network": "xhttp", "security": "tls",
       "tlsSettings": {"serverName": "$cf_domain", "fingerprint": "chrome"},
       "xhttpSettings": {"path": "$cf_path", "mode": "packet-up"}}}
  ]
}
EOF
	/usr/local/bin/xray run -test -c /usr/local/etc/xray-relay.json >/dev/null || { msg_err "xray config check failed"; /usr/local/bin/xray run -test -c /usr/local/etc/xray-relay.json; exit 1; }
	cat > /etc/systemd/system/xray-relay.service <<'EOF'
[Unit]
Description=relay to the main server through Cloudflare
After=network-online.target
Wants=network-online.target

[Service]
DynamicUser=yes
AmbientCapabilities=CAP_NET_BIND_SERVICE
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
NoNewPrivileges=yes
LimitNOFILE=1048576
ExecStart=/usr/local/bin/xray run -c /usr/local/etc/xray-relay.json
Restart=on-failure
RestartSec=3s

[Install]
WantedBy=multi-user.target
EOF
	relay_sysctl
	relay_ufw
	systemctl daemon-reload
	systemctl enable xray-relay >/dev/null 2>&1
	systemctl restart xray-relay
	sleep 2
	systemctl is-active --quiet xray-relay || { msg_err "xray-relay did not start"; journalctl -u xray-relay -n 20 --no-pager; exit 1; }
	code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "https://$cf_domain/")
	[[ "$code" =~ ^[2-4] ]] || msg_err "https://$cf_domain/ answered '$code' from here, check that Cloudflare is reachable from the relay"
	relay_ip=$(curl -s4 --max-time 10 ipv4.icanhazip.com | tr -d '[:space:]')
	msg_ok "Relay ready: ${relay_ip:-this server}:443 -> Cloudflare ($cf_domain) -> main server (tcp$([[ "$udp" == *y* ]] && echo ' + udp'))"
	msg_inf "On the main server, if not done yet:  xui-tools relay add ${relay_ip:-RELAY_IP}"
	msg_inf "Logs:  journalctl -u xray-relay -f"
	msg_inf "Remove:  sudo bash $0 -uninstall y"
	exit 0
fi

while [[ -z "$target" ]]; do
	echo -en "Main server IP or REALITY domain (grey cloud, not Cloudflare): " && read target
done
target=$(echo "$target" | tr -d '[:space:]')
[[ "$target" =~ ^[A-Za-z0-9.-]+$ ]] || { msg_err "Bad target: $target"; exit 1; }

if [[ "$target" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]]; then
	main_ip="$target"
else
	main_ip=$(getent ahostsv4 "$target" | awk 'NR==1{print $1}')
	[[ -n "$main_ip" ]] || { msg_err "$target does not resolve"; exit 1; }
fi
if [[ "$main_ip" =~ ^(104\.(1[6-9]|2[0-7])\.|131\.0\.7[2-5]\.|172\.(6[4-9]|7[01])\.|188\.114\.(9[6-9]|10[0-9]|11[01])\.|162\.15[89]\.|141\.101\.|108\.162\.|190\.93\.|197\.234\.|198\.41\.|173\.245\.|103\.(21|22|31)\.) ]]; then
	msg_err "$target -> $main_ip is Cloudflare, REALITY can not go through it, use the main server IP or the REALITY domain"
	exit 1
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q nginx libnginx-mod-stream netcat-openbsd ufw curl

if ! nc -z -w 5 "$main_ip" 443; then
	msg_err "Relay can not reach $main_ip:443, check the main server firewall or try another relay provider"
	exit 1
fi

systemctl disable --now xray-relay 2>/dev/null
rm -f "$NGX/sites-enabled/default"
mkdir -p "$NGX/stream-enabled"
grep -qF "stream-enabled/*.conf" "$NGX/nginx.conf" || echo "stream { include $NGX/stream-enabled/*.conf; }" >> "$NGX/nginx.conf"
sed -i '/^\s*worker_rlimit_nofile/d' "$NGX/nginx.conf"
sed -i "/worker_connections/c\    worker_connections 16384;" "$NGX/nginx.conf"
echo "worker_rlimit_nofile 200000;" >> "$NGX/nginx.conf"

{
	cat <<EOF
server {
    listen 443 reuseport;
    listen [::]:443 reuseport;
    proxy_pass $main_ip:443;
    proxy_connect_timeout 5s;
    proxy_timeout 1h;
}
server {
    listen 80;
    listen [::]:80;
    proxy_pass $main_ip:80;
    proxy_connect_timeout 5s;
    proxy_timeout 60s;
}
EOF
	[[ "$udp" == *y* ]] && cat <<EOF
server {
    listen 443 udp;
    listen [::]:443 udp;
    proxy_pass $main_ip:443;
    proxy_timeout 1h;
}
EOF
} > "$NGX/stream-enabled/relay.conf"

[[ -f /proc/net/if_inet6 ]] || sed -i '/listen \[::\]/d' "$NGX/stream-enabled/relay.conf"

relay_sysctl
relay_ufw

if ! nginx -t; then
	msg_err "nginx config failed, see above"
	exit 1
fi
systemctl enable nginx >/dev/null 2>&1
systemctl restart nginx

relay_ip=$(curl -s4 --max-time 10 ipv4.icanhazip.com | tr -d '[:space:]')
msg_ok "Relay ready: ${relay_ip:-this server}:443 -> $main_ip:443 (tcp$([[ "$udp" == *y* ]] && echo ' + udp'))"
msg_inf "On the main server run:  xui-tools relay add ${relay_ip:-RELAY_IP}"
msg_inf "Clients update the subscription and use the -relay profiles"
msg_inf "Remove:  sudo bash $0 -uninstall y"
