#!/bin/bash
[[ $EUID -ne 0 ]] && echo "Run as root: sudo bash $0" && exit 1
msg_ok() { echo -e "\e[1;42m $1 \e[0m";}
msg_err() { echo -e "\e[1;41m $1 \e[0m";}
msg_inf() { echo -e "\e[1;34m$1\e[0m";}

XUIDB="${XUIDB:-/etc/x-ui/x-ui.db}"
XCONF="${XCONF:-/usr/local/x-ui/bin/config.json}"
XRAY="${XRAY:-/usr/local/x-ui/bin/xray-linux-$( [[ "$(uname -m)" == aarch64 ]] && echo arm64 || echo amd64 )}"
ASSETS="${XRAY_LOCATION_ASSET:-$(dirname "$XRAY")}"
EXIT_CONF=/usr/local/etc/xray-exit.json
GEODIR="${GEODIR:-/etc/x-ui/geoexit}"
PROBE_URL="${PROBE_URL:-https://www.gstatic.com/generate_204}"

mode="$1"; shift
remove=""; main_ip=""; relay_ip=""; port=8443; sni="ya.ru"; uuid=""; pbk=""; sid=""; countries="ru"; name=""; nodat=""; xray_version="v26.12.22"; args=()
while [ "$#" -gt 0 ]; do
	case "$1" in
		-remove) remove=y; shift 1;;
		-main_ip) main_ip="$2"; shift 2;;
		-relay_ip) relay_ip="$2"; shift 2;;
		-port) port="$2"; shift 2;;
		-sni) sni="$2"; shift 2;;
		-uuid) uuid="$2"; shift 2;;
		-pbk) pbk="$2"; shift 2;;
		-sid) sid="$2"; shift 2;;
		-countries) countries="$2"; shift 2;;
		-name) name="$2"; shift 2;;
		-nodat) nodat=y; shift 1;;
		-xray_version) xray_version="$2"; shift 2;;
		*) args+=("$1"); shift 1;;
	esac
done

usage() {
	echo "on the relay:  sudo bash $0 relay -main_ip MAIN_IP [-port 8443] [-sni ya.ru]"
	echo "on the main:   sudo bash $0 main -relay_ip RELAY_IP -port P -uuid U -pbk K -sid S -sni ya.ru [-countries ru,tr,ua|all] [-name ru] [-nodat]"
	echo "list:          sudo bash $0 list -name ru add|del example.com 1.2.3.0/24 ext:NAME:category ..."
	echo "               sudo bash $0 list -name ru url add|del https://example.com/domains.txt"
	echo "               sudo bash $0 list -name ru dat add site|ip NAME /path/file.dat|URL  |  dat del NAME"
	echo "               sudo bash $0 list -name ru rtf  |  update  |  show  |  apply"
	echo "undo:          sudo bash $0 relay -remove  |  sudo bash $0 main -remove [-name ru]"
	exit 1
}

is_ip() { [[ "$1" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]]; }

relay_exit() {
	if [[ -n "$remove" ]]; then
		systemctl disable --now xray-exit 2>/dev/null
		rm -f /etc/systemd/system/xray-exit.service "$EXIT_CONF"
		systemctl daemon-reload
		command -v ufw >/dev/null && ufw status numbered | awk -F'[][]' '/xray-exit/{print $2}' | sort -rn | while read -r n; do ufw --force delete "$n" >/dev/null; done
		msg_ok "xray-exit removed"
		return
	fi
	is_ip "$main_ip" || usage
	[[ "$port" =~ ^[0-9]+$ ]] && (( port > 0 && port < 65536 )) || usage
	ss -lnt "( sport = :$port )" | grep -q LISTEN && ! systemctl is-active --quiet xray-exit && { msg_err "port $port is busy, pass -port"; exit 1; }
	command -v curl >/dev/null && command -v unzip >/dev/null || { apt-get update -q && apt-get install -y -q curl unzip; }
	if [[ ! -x /usr/local/bin/xray ]]; then
		case "$(uname -m)" in
			x86_64|amd64) zip=Xray-linux-64.zip ;;
			aarch64|arm64) zip=Xray-linux-arm64-v8a.zip ;;
			*) msg_err "unsupported arch $(uname -m)"; exit 1 ;;
		esac
		tmp=$(mktemp -d)
		curl -fsSL "https://github.com/XTLS/Xray-core/releases/$([[ "$xray_version" == latest ]] && echo latest/download || echo "download/$xray_version")/$zip" -o "$tmp/x.zip" \
			&& unzip -qo "$tmp/x.zip" xray -d "$tmp" && install -m 755 "$tmp/xray" /usr/local/bin/xray || { msg_err "xray download failed"; rm -rf "$tmp"; exit 1; }
		rm -rf "$tmp"
	fi
	if [[ -f "$EXIT_CONF" ]]; then
		uuid=$(jq -r '.inbounds[0].settings.clients[0].id' "$EXIT_CONF")
		priv=$(jq -r '.inbounds[0].streamSettings.realitySettings.privateKey' "$EXIT_CONF")
		sid=$(jq -r '.inbounds[0].streamSettings.realitySettings.shortIds[0]' "$EXIT_CONF")
	else
		uuid=$(/usr/local/bin/xray uuid)
		keys=$(/usr/local/bin/xray x25519)
		priv=$(echo "$keys" | awk '/^Private/{print $NF; exit}')
		sid=$(openssl rand -hex 8)
	fi
	pbk=$(/usr/local/bin/xray x25519 -i "$priv" | awk '/^(Password|Public)/{print $NF; exit}')
	[[ -n "$uuid" && -n "$priv" && -n "$pbk" && -n "$sid" ]] || { msg_err "can not make REALITY keys"; exit 1; }
	cat > "$EXIT_CONF" <<EOF
{
  "log": {"loglevel": "warning"},
  "inbounds": [{
    "listen": "0.0.0.0", "port": $port, "protocol": "vless",
    "settings": {"clients": [{"id": "$uuid", "flow": "xtls-rprx-vision"}], "decryption": "none"},
    "streamSettings": {"network": "tcp", "security": "reality",
      "realitySettings": {"target": "$sni:443", "serverNames": ["$sni"], "privateKey": "$priv", "shortIds": ["$sid"]}}
  }],
  "outbounds": [{"tag": "direct", "protocol": "freedom"}]
}
EOF
	chmod 644 "$EXIT_CONF"
	/usr/local/bin/xray run -test -c "$EXIT_CONF" >/dev/null || { msg_err "xray config check failed"; /usr/local/bin/xray run -test -c "$EXIT_CONF"; exit 1; }
	cat > /etc/systemd/system/xray-exit.service <<EOF
[Unit]
Description=xray exit for country traffic from the main server
After=network-online.target
Wants=network-online.target

[Service]
DynamicUser=yes
AmbientCapabilities=CAP_NET_BIND_SERVICE
ExecStart=/usr/local/bin/xray run -c $EXIT_CONF
Restart=on-failure
RestartSec=5
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
EOF
	systemctl daemon-reload
	systemctl enable xray-exit >/dev/null 2>&1
	systemctl restart xray-exit
	sleep 2
	systemctl is-active --quiet xray-exit || { msg_err "xray-exit did not start"; journalctl -u xray-exit -n 20 --no-pager; exit 1; }
	if command -v ufw >/dev/null && ufw status | grep -q 'Status: active'; then
		ufw allow from "$main_ip" to any port "$port" proto tcp comment xray-exit >/dev/null
	else
		msg_inf "ufw is off, port $port is open for everyone, allow it only for $main_ip in the provider firewall"
	fi
	msg_ok "xray-exit listens on $port, only $main_ip should use it"
	ip4=$(curl -s4 --max-time 10 ipv4.icanhazip.com | tr -d '[:space:]')
	msg_inf "on the main server run:"
	echo "  sudo bash patch_geoexit.sh main -relay_ip ${ip4:-RELAY_IP} -port $port -uuid $uuid -pbk $pbk -sid $sid -sni $sni -countries ru -name ru"
	msg_inf "for a server that takes all other traffic use -countries all -name exit instead"
}

preset() {
	case "$1" in
		ru) echo vk.com vk.me vkuser.net userapi.com vk-cdn.net mycdn.me yandex.com yandex.net yastatic.net yandexcloud.net sberbank.com avito.st ;;
		tr) echo trendyol.com dsmcdn.com hepsiburada.com hepsiburada.net sahibinden.com n11.com yemeksepeti.com getir.com akbank.com papara.com bip.com eksisozluk.com haberturk.com blutv.com exxen.com puhutv.com ;;
		ua) echo ukr.net meest.com ;;
	esac
}

preset_dat() {
	case "$1" in
		ru) echo rtf https://github.com/runetfreedom/russia-v2ray-rules-dat/releases/latest/download/geosite.dat ru-available-only-inside category-gov-ru category-bank-ru category-retail-ru category-ecommerce-ru ;;
		ir) echo irdat https://github.com/Chocolate4U/Iran-v2ray-rules/releases/latest/download/geosite.dat ir category-gov-ir category-bank-ir category-payment-ir ;;
	esac
}

use_preset_dat() {
	local n url c
	read -r n url c <<< "$(preset_dat "$1")"
	[[ -n "$n" ]] || return 0
	awk -v n="$n" '$2 != n' "$GEODIR/$tag.dats" > "$GEODIR/$tag.dats.new"
	echo "site $n $url" >> "$GEODIR/$tag.dats.new"
	mv "$GEODIR/$tag.dats.new" "$GEODIR/$tag.dats"
	for c in $c; do grep -qxF "ext:$n:$c" "$GEODIR/$tag.list" || echo "ext:$n:$c" >> "$GEODIR/$tag.list"; done
}

add_entry() {
	local e="${1,,}" n k
	e="${e#http://}"; e="${e#https://}"; e="${e#\*.}"; e="${e#.}"
	[[ "$e" =~ ^[0-9a-f.:]+/[0-9]{1,3}$ ]] || e="${e%%/*}"
	if [[ "$e" =~ ^ext:([a-z0-9]+):(.+)$ ]]; then
		n="${BASH_REMATCH[1]}"
		k=$(awk -v n="$n" '$2 == n {print $1; exit}' "$GEODIR/$tag.dats" 2>/dev/null)
		[[ -z "$k" || -e "$ASSETS/$tag-$n.dat" ]] || { msg_err "dat $n is not downloaded yet, skip $1 until list -name ${name:-NAME} update"; return 0; }
		case "$k" in
			site) rules_d+=("ext:$tag-$n.dat:${BASH_REMATCH[2]}") ;;
			ip) rules_i+=("ext:$tag-$n.dat:${BASH_REMATCH[2]}") ;;
			*) msg_err "no dat $n, add it with: list -name ${name:-NAME} dat add site|ip $n PATH|URL"; return 1 ;;
		esac
	elif [[ "$e" == geoip:* || "$e" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}(/[0-9]{1,2})?$ || ( "$e" == *:*:* && "$e" =~ ^[0-9a-f:]+(/[0-9]{1,3})?$ ) ]]; then
		rules_i+=("$e")
	elif [[ "$e" =~ ^(domain|full|regexp|keyword|geosite): ]]; then
		rules_d+=("$e")
	elif [[ "$e" =~ ^[a-z0-9_.-]+\.[a-z0-9-]+$ ]]; then
		rules_d+=("domain:$e")
	else
		return 1
	fi
}

url_cache() { echo "$GEODIR/cache/$tag-$(echo -n "$1" | md5sum | cut -c1-12).txt"; }

fetch() {
	curl -fsSL --max-time 600 -o "$2.tmp" "$1" && [[ -s "$2.tmp" ]] && mv "$2.tmp" "$2" || { rm -f "$2.tmp"; msg_err "download failed: $1"; return 1; }
}

fetch_all() {
	local u k n src
	mkdir -p "$GEODIR/cache" "$GEODIR/dat"
	while read -r u; do
		[[ -n "$u" ]] || continue
		[[ -s "$(url_cache "$u")" && "$1" != force ]] || fetch "$u" "$(url_cache "$u")"
	done < <(cat "$GEODIR/$tag.urls" 2>/dev/null)
	while read -r k n src; do
		[[ "$src" == http* ]] || continue
		[[ -s "$GEODIR/dat/$tag-$n.dat" && "$1" != force ]] || fetch "$src" "$GEODIR/dat/$tag-$n.dat"
	done < <(cat "$GEODIR/$tag.dats" 2>/dev/null)
}

link_dats() {
	local k n src
	while read -r k n src; do
		[[ -n "$n" ]] || continue
		[[ "$src" == http* ]] && src="$GEODIR/dat/$tag-$n.dat"
		[[ -f "$src" ]] || { msg_err "dat $n: $src not found"; continue; }
		ln -sfn "$(realpath "$src")" "$ASSETS/$tag-$n.dat"
	done < <(cat "$GEODIR/$tag.dats" 2>/dev/null)
}

build_rules() {
	local cc t e f bad=0 test_conf
	rules_d=(); rules_i=()
	for cc in $(tr ',' ' ' < "$GEODIR/$tag.countries"); do
		rules_i+=("geoip:$cc")
		rules_d+=("domain:$cc")
		[[ "$cc" == ru ]] && rules_d+=("domain:su" "domain:xn--p1ai")
		for t in "geosite:category-$cc" "geosite:category-gov-$cc"; do
			test_conf=$(mktemp --suffix=.json)
			echo "{\"routing\":{\"rules\":[{\"type\":\"field\",\"domain\":[\"$t\"],\"outboundTag\":\"x\"}]},\"outbounds\":[{\"tag\":\"x\",\"protocol\":\"freedom\"}]}" > "$test_conf"
			"$XRAY" run -test -c "$test_conf" >/dev/null 2>&1 && rules_d+=("$t")
			rm -f "$test_conf"
		done
		for e in $(preset "$cc"); do rules_d+=("domain:$e"); done
	done
	link_dats
	while read -r e; do [[ -n "$e" ]] && { add_entry "$e" || { msg_err "skip bad entry: $e"; }; }; done < "$GEODIR/$tag.list"
	while read -r f; do
		[[ -s "$f" ]] || continue
		while read -r e; do add_entry "$e" || bad=$((bad + 1)); done < <(sed 's/#.*//; s/^\(0\.0\.0\.0\|127\.0\.0\.1\)[[:space:]]\+//; s/^[[:space:]]*//; s/[[:space:]]*$//' "$f" | awk 'NF == 1')
	done < <(while read -r u; do [[ -n "$u" ]] && url_cache "$u"; done < <(cat "$GEODIR/$tag.urls" 2>/dev/null))
	(( bad > 0 )) && msg_inf "skipped $bad lines from url lists that are not domains or ips"
	mapfile -t rules_d < <(printf '%s\n' "${rules_d[@]}" | awk '!seen[$0]++')
	mapfile -t rules_i < <(printf '%s\n' "${rules_i[@]}" | awk '!seen[$0]++')
	test_conf=$(mktemp --suffix=.json)
	dump_rules
	jq -n --rawfile d "$GEODIR/.d" --rawfile i "$GEODIR/.i" \
		'{"routing": {"rules": [{"type": "field", "domain": ($d | split("\n") | map(select(. != ""))), "outboundTag": "x"}, {"type": "field", "ip": ($i | split("\n") | map(select(. != ""))), "outboundTag": "x"}]}, "outbounds": [{"tag": "x", "protocol": "freedom"}]}' > "$test_conf"
	if ! "$XRAY" run -test -c "$test_conf" >/dev/null 2>&1; then
		msg_err "xray does not accept the list"
		"$XRAY" run -test -c "$test_conf" 2>&1 | tail -1
		rm -f "$test_conf"; return 1
	fi
	rm -f "$test_conf"
}

read_tpl() {
	tpl=$(sqlite3 "$XUIDB" "SELECT value FROM settings WHERE key = 'xrayTemplateConfig';")
	[[ -n "$tpl" ]] || tpl=$(jq 'del(.inbounds[] | select((.tag // "") | startswith("inbound-")))' "$XCONF" 2>/dev/null)
	jq -e '.outbounds and .routing.rules' <<< "$tpl" >/dev/null 2>&1 || { msg_err "cannot read xray template from $XUIDB or $XCONF, start x-ui once and retry"; exit 1; }
}

dump_rules() {
	printf '%s\n' "${rules_d[@]}" > "$GEODIR/.d"
	printf '%s\n' "${rules_i[@]}" > "$GEODIR/.i"
}

set_rules() {
	dump_rules
	tpl=$(jq --arg t "$tag" --rawfile d "$GEODIR/.d" --rawfile i "$GEODIR/.i" '
		($d | split("\n") | map(select(. != ""))) as $d | ($i | split("\n") | map(select(. != ""))) as $i
		| .routing.domainStrategy = (if .routing.domainStrategy == "IPOnDemand" then "IPOnDemand" else "IPIfNonMatch" end)
		| .routing.rules |= (map(select(.outboundTag != $t)) + [{"type": "field", "domain": $d, "outboundTag": $t}, {"type": "field", "ip": $i, "outboundTag": $t}])' <<< "$tpl")
	catchall_last
}

sync_all() {
	local t all=()
	for t in $(jq -r '.outbounds[].tag // empty' <<< "$tpl"); do
		[[ "$(cat "$GEODIR/$t.countries" 2>/dev/null)" == all ]] && all+=("$t")
	done
	tpl=$(jq --argjson a "$(printf '%s\n' "${all[@]}" | jq -R 'select(. != "")' | jq -s .)" --arg probe "$PROBE_URL" '
		.routing.rules |= map(select(.ruleTag != "geoexit-all"))
		| .routing.balancers = ((.routing.balancers // []) | map(select(.tag != "geoexit-all")))
		| if ($a | length) > 0 then
			.routing.rules += [{"type": "field", "network": "tcp,udp", "balancerTag": "geoexit-all", "ruleTag": "geoexit-all"}]
			| .routing.balancers += [{"tag": "geoexit-all", "selector": $a, "strategy": {"type": "leastPing"}}
				+ (if any(.outbounds[]; .tag == "direct") then {"fallbackTag": "direct"} else {} end)]
		else . end
		| if (.routing.balancers | length) == 0 then del(.routing.balancers) else . end
		| (((.burstObservatory.subjectSelector // []) | map(select(startswith("geo-exit-") | not))) + $a) as $sel
		| if ($sel | length) == 0 then del(.burstObservatory)
		else .burstObservatory.subjectSelector = $sel
			| .burstObservatory.pingConfig //= {"destination": $probe, "connectivity": "", "interval": "30s", "sampling": 2, "timeout": "5s"}
		end' <<< "$tpl")
	catchall_last
	all_exits=("${all[@]}")
}

catchall_last() {
	tpl=$(jq '.routing.rules |= (map(select(.ruleTag != "geoexit-all")) + map(select(.ruleTag == "geoexit-all")))' <<< "$tpl")
}

write_tpl() {
	local bk="${XUIDB}.bak-geoexit-$(date +%F_%H%M%S)" ns=0
	[[ -z "$remove" ]] && ns=$(sqlite3 "$XUIDB" "SELECT count(*) FROM inbounds WHERE NOT json_valid(sniffing) OR json_extract(sniffing, '\$.enabled') IS NOT 1 OR json_extract(sniffing, '\$.routeOnly') IS NOT 1;" 2>/dev/null)
	if [[ "$1" != force && "${ns:-0}" == 0 && "$tpl" == "$(sqlite3 "$XUIDB" "SELECT value FROM settings WHERE key = 'xrayTemplateConfig';")" ]]; then
		echo "rules did not change, x-ui not restarted"
		return
	fi
	cp -a "$XUIDB" "$bk"
	systemctl stop x-ui
	if [[ "${ns:-0}" != 0 ]]; then
		sqlite3 "$XUIDB" "UPDATE inbounds SET sniffing = json_insert(json_set(CASE WHEN json_valid(sniffing) THEN sniffing ELSE '{}' END, '\$.enabled', json('true'), '\$.routeOnly', json('true')), '\$.destOverride', json('[\"http\",\"tls\",\"quic\"]'), '\$.metadataOnly', json('false'));"
		msg_inf "sniffing turned on in $ns inbounds (routeOnly, only for routing), so domain rules work when the client sends an IP"
	fi
	printf '%s' "$tpl" > "$GEODIR/.tpl"
	sqlite3 "$XUIDB" "DELETE FROM settings WHERE key = 'xrayTemplateConfig'; INSERT INTO settings (key, value) VALUES ('xrayTemplateConfig', CAST(readfile('$GEODIR/.tpl') AS TEXT));"
	rm -f "$GEODIR/.tpl"
	systemctl start x-ui
	echo "backup: $bk"
	echo "undo: systemctl stop x-ui; cp $bk $XUIDB; systemctl start x-ui"
	[[ -n "$remove" ]] && return
	sleep 5
	jq -e --arg t "$tag" 'any(.outbounds[]; .tag == $t)' "$XCONF" >/dev/null 2>&1 || { msg_err "x-ui did not apply the new config, check: journalctl -u x-ui -n 30"; exit 1; }
}

main_prep() {
	[[ -z "$name" || "$name" =~ ^[a-z0-9]+$ ]] || { msg_err "bad -name, use a-z and 0-9"; exit 1; }
	tag="geo-exit${name:+-$name}"
	mkdir -p "$GEODIR"
	command -v jq >/dev/null && command -v sqlite3 >/dev/null || { msg_err "need jq and sqlite3"; exit 1; }
	[[ -f "$XUIDB" ]] || { msg_err "$XUIDB not found"; exit 1; }
	[[ -x "$XRAY" ]] || { msg_err "$XRAY not found"; exit 1; }
}

main_exit() {
	local tpl tag rules_d=() rules_i=() cc all_exits=()
	main_prep
	read_tpl
	if [[ -n "$remove" ]]; then
		tpl=$(jq --arg t "$tag" '.outbounds |= map(select(.tag != $t)) | .routing.rules |= map(select(.outboundTag != $t))' <<< "$tpl")
		rm -f "$GEODIR/$tag".* "$GEODIR/cache/$tag-"* "$GEODIR/dat/$tag-"* "$ASSETS/$tag-"*.dat
		sync_all
		write_tpl
		msg_ok "$tag removed"
		return
	fi
	is_ip "$relay_ip" && [[ "$port" =~ ^[0-9]+$ && -n "$uuid" && -n "$pbk" && -n "$sid" && -n "$sni" ]] || usage
	[[ "$countries" == all || "$countries" =~ ^[a-z]{2}(,[a-z]{2})*$ ]] || { msg_err "bad -countries, use two letter codes like ru,tr,ua or all"; exit 1; }
	echo "$countries" > "$GEODIR/$tag.countries"
	touch "$GEODIR/$tag.list" "$GEODIR/$tag.dats"
	if [[ "$countries" != all ]]; then
		[[ -n "$nodat" ]] || for cc in ${countries//,/ }; do use_preset_dat "$cc"; done
		fetch_all
		build_rules || exit 1
	fi
	tpl=$(jq --arg t "$tag" --arg ip "$relay_ip" --argjson port "$port" --arg id "$uuid" --arg pbk "$pbk" --arg sid "$sid" --arg sni "$sni" '
		.outbounds |= (map(select(.tag != $t)) + [{"tag": $t, "protocol": "vless",
			"settings": {"address": $ip, "port": $port, "id": $id, "encryption": "none", "flow": "xtls-rprx-vision"},
			"streamSettings": {"network": "tcp", "security": "reality",
				"realitySettings": {"serverName": $sni, "fingerprint": "chrome", "publicKey": $pbk, "shortId": $sid}}}])' <<< "$tpl")
	if [[ "$countries" == all ]]; then
		tpl=$(jq --arg t "$tag" '.routing.rules |= map(select(.outboundTag != $t))' <<< "$tpl")
		sync_all
		write_tpl
		msg_ok "all other traffic now exits through the fastest of: ${all_exits[*]}, country exits still go first"
		echo "if all of them are down it exits from this server again"
		return
	fi
	set_rules
	write_tpl
	msg_ok "traffic to ${countries} now exits through $relay_ip"
	echo "domains: ${#rules_d[@]}, ips: ${#rules_i[@]}, your list: $GEODIR/$tag.list"
	[[ -s "$GEODIR/$tag.dats" ]] && ! crontab -l 2>/dev/null | grep -qF "list${name:+ -name $name} update" \
		&& msg_inf "to refresh dat files every day: (crontab -l; echo '30 4 * * * bash $(realpath "$0") list${name:+ -name $name} update >/dev/null 2>&1') | crontab -"
}

list_exit() {
	local tpl tag rules_d=() rules_i=() act="${args[0]}" sub="${args[1]}" e force=""
	main_prep
	[[ -f "$GEODIR/$tag.countries" ]] || { msg_err "no $tag yet, run main first"; exit 1; }
	[[ "$(cat "$GEODIR/$tag.countries")" != all ]] || { msg_err "$tag takes all traffic, lists are not used there"; exit 1; }
	for e in list urls dats; do touch "$GEODIR/$tag.$e"; cp "$GEODIR/$tag.$e" "$GEODIR/$tag.$e.old"; done
	case "$act" in
		add)
			for e in "${args[@]:1}"; do grep -qxF -- "$e" "$GEODIR/$tag.list" || echo "$e" >> "$GEODIR/$tag.list"; done ;;
		del)
			for e in "${args[@]:1}"; do grep -vxF -- "$e" "$GEODIR/$tag.list" > "$GEODIR/$tag.list.new"; mv "$GEODIR/$tag.list.new" "$GEODIR/$tag.list"; done ;;
		url)
			case "$sub" in
				add) for e in "${args[@]:2}"; do [[ "$e" == http* ]] || { msg_err "not a url: $e"; exit 1; }; grep -qxF -- "$e" "$GEODIR/$tag.urls" || echo "$e" >> "$GEODIR/$tag.urls"; done ;;
				del) for e in "${args[@]:2}"; do grep -vxF -- "$e" "$GEODIR/$tag.urls" > "$GEODIR/$tag.urls.new"; mv "$GEODIR/$tag.urls.new" "$GEODIR/$tag.urls"; rm -f "$(url_cache "$e")"; done ;;
				*) usage ;;
			esac ;;
		dat)
			case "$sub" in
				add)
					[[ "${args[2]}" =~ ^(site|ip)$ && "${args[3]}" =~ ^[a-z0-9]+$ && -n "${args[4]}" ]] || usage
					[[ "${args[4]}" == http* || -f "${args[4]}" ]] || { msg_err "${args[4]} not found"; exit 1; }
					awk -v n="${args[3]}" '$2 != n' "$GEODIR/$tag.dats" > "$GEODIR/$tag.dats.new"
					echo "${args[2]} ${args[3]} ${args[4]}" >> "$GEODIR/$tag.dats.new"
					mv "$GEODIR/$tag.dats.new" "$GEODIR/$tag.dats"
					rm -f "$GEODIR/dat/$tag-${args[3]}.dat" ;;
				del)
					awk -v n="${args[2]}" '$2 != n' "$GEODIR/$tag.dats" > "$GEODIR/$tag.dats.new"; mv "$GEODIR/$tag.dats.new" "$GEODIR/$tag.dats"
					grep -v "^ext:${args[2]}:" "$GEODIR/$tag.list" > "$GEODIR/$tag.list.new"; mv "$GEODIR/$tag.list.new" "$GEODIR/$tag.list"
					rm -f "$GEODIR/dat/$tag-${args[2]}.dat" "$ASSETS/$tag-${args[2]}.dat" ;;
				*) usage ;;
			esac ;;
		rtf) use_preset_dat ru ;;
		update) force=force ;;
		show)
			echo "countries: $(cat "$GEODIR/$tag.countries")"
			for e in $(tr ',' ' ' < "$GEODIR/$tag.countries"); do echo "preset $e: $(preset "$e")"; done
			echo "your list ($GEODIR/$tag.list):"; cat "$GEODIR/$tag.list"
			echo "url lists ($GEODIR/$tag.urls):"; cat "$GEODIR/$tag.urls"
			echo "dat files ($GEODIR/$tag.dats, kind name source):"; cat "$GEODIR/$tag.dats"
			rm -f "$GEODIR/$tag".*.old
			return ;;
		apply) ;;
		*) usage ;;
	esac
	fetch_all "$force"
	if ! build_rules; then
		for e in list urls dats; do mv "$GEODIR/$tag.$e.old" "$GEODIR/$tag.$e"; done
		link_dats
		msg_err "lists not changed"; exit 1
	fi
	rm -f "$GEODIR/$tag".*.old
	read_tpl
	jq -e --arg t "$tag" 'any(.outbounds[]; .tag == $t)' <<< "$tpl" >/dev/null || { msg_err "no $tag outbound in the xray template, run main again"; exit 1; }
	set_rules
	write_tpl "$force"
	msg_ok "$tag: domains ${#rules_d[@]}, ips ${#rules_i[@]}"
	[[ "$act" == url || "$act" == dat || "$act" == rtf ]] && ! crontab -l 2>/dev/null | grep -qF "list${name:+ -name $name} update" \
		&& msg_inf "to refresh url lists and dat files every day: (crontab -l; echo '30 4 * * * bash $(realpath "$0") list${name:+ -name $name} update >/dev/null 2>&1') | crontab -"
}

case "$mode" in
	relay) relay_exit ;;
	main) main_exit ;;
	list) list_exit ;;
	*) usage ;;
esac
