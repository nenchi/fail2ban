#!/bin/bash
# Release gate for the image: what the NAS jail relies on (traefik repo, start-with-ignore.sh):
#   1. server starts and answers            (healthcheck: fail2ban-client ping)
#   2. stock sshd filter matches the auth.log lines of Ubuntu 26.04 / OpenSSH 10 (sshd-session)
#   3. end to end: failed logins in a log → jail bans → iptables rule (iptables-multiport, as on the NAS)
#   4. ipset works as start-with-ignore.sh uses it (abuseipdb: create/add/swap/destroy)
#   5. fail2ban-client output that f2b-api.py parses (homebot unban/whitelist): status, banned, ignoreip, unban
#   6. tools the start script and actions call: curl, python3 stdlib modules of f2b-api.py, busybox date/grep
set -u
IMG=$1
T=$(mktemp -d); C=f2b-smoke
fail() { echo "FAIL: $*"; docker logs "$C" 2>&1 | tail -30; docker rm -f "$C" >/dev/null 2>&1; exit 1; }

# -- 2. filter: one line per format, each must match (documentation IPs) -------------------------
ts=$(date -u +%Y-%m-%dT%H:%M:%S.000000+00:00)
cat > "$T/formats.log" <<L
$ts nas sshd-session[1001]: Failed password for root from 203.0.113.10 port 50001 ssh2
$ts nas sshd-session[1002]: Failed password for invalid user admin from 203.0.113.11 port 50002 ssh2
$ts nas sshd-session[1003]: Invalid user oracle from 203.0.113.12 port 50003
$ts nas sshd[1004]: Failed password for root from 203.0.113.13 port 50004 ssh2
L
n=0
while IFS= read -r line; do
  n=$((n+1))
  out=$(docker run --rm --entrypoint fail2ban-regex "$IMG" "$line" sshd 2>&1)
  echo "$out" | grep -qE 'Lines: 1 lines, 0 ignored, 1 matched' \
    && echo "OK: filter sshd matches format $n" \
    || { echo "$out" | tail -15; fail "filter sshd does not match: $line"; }
done < "$T/formats.log"

# -- 1 + 3. server with the NAS jail settings, fed failed logins ---------------------------------
cat > "$T/jail.local" <<J
[DEFAULT]
bantime  = 10m
findtime = 10m
maxretry = 5
[sshd]
enabled = true
filter = sshd
logpath = /testlog/auth.log
action = iptables-multiport[name=sshd, port=ssh, protocol=tcp]
J
: > "$T/auth.log"; chmod 666 "$T/auth.log"
docker run -d --name "$C" --cap-add NET_ADMIN --cap-add NET_RAW \
  --tmpfs /var/lib/fail2ban --tmpfs /var/run/fail2ban \
  -v "$T/jail.local:/etc/fail2ban/jail.local:ro" -v "$T:/testlog" \
  --entrypoint fail2ban-server "$IMG" -f -x --logtarget STDOUT --loglevel INFO start >/dev/null || fail "container did not start"
for _ in $(seq 1 30); do docker exec "$C" fail2ban-client ping 2>/dev/null | grep -q pong && break; sleep 1; done
docker exec "$C" fail2ban-client ping 2>/dev/null | grep -q pong || fail "no pong after 30s"
echo "OK: fail2ban-client ping → pong ($(docker exec "$C" fail2ban-client version))"

for i in 1 2 3 4 5 6; do
  echo "$(date -u +%Y-%m-%dT%H:%M:%S.000000+00:00) nas sshd-session[20$i]: Failed password for root from 198.51.100.7 port 4000$i ssh2" >> "$T/auth.log"
done
for _ in $(seq 1 20); do
  docker exec "$C" fail2ban-client status sshd 2>/dev/null | grep -q 198.51.100.7 && break; sleep 1
done
docker exec "$C" fail2ban-client status sshd | grep -q 198.51.100.7 || { docker exec "$C" fail2ban-client status sshd; fail "198.51.100.7 not banned"; }
echo "OK: 6 failed logins → 198.51.100.7 banned"
docker exec "$C" iptables -S 2>&1 | grep -q '198.51.100.7' || { docker exec "$C" iptables -S; fail "no iptables rule for the ban"; }
echo "OK: iptables rule in place"

# -- 4. ipset, the way start-with-ignore.sh loads the abuseipdb list --------------------------------
docker exec "$C" sh -c 'set -e
  ipset create abuseipdb hash:net maxelem 200000 -exist
  ipset create abuseipdb-new hash:net maxelem 200000 -exist
  ipset flush abuseipdb-new
  ipset add abuseipdb-new 192.0.2.0/24 -exist
  ipset del abuseipdb-new 192.0.2.0/24
  ipset add abuseipdb-new 203.0.113.0/24 -exist
  ipset swap abuseipdb-new abuseipdb
  ipset destroy abuseipdb-new
  ipset test abuseipdb 203.0.113.9
  iptables -I INPUT 1 -m set --match-set abuseipdb src -j DROP
  iptables -C INPUT -m set --match-set abuseipdb src -j DROP' >/dev/null 2>&1 || fail "ipset / iptables match-set"
echo "OK: ipset create/flush/add/del/swap/destroy + iptables --match-set"
# the NAS host (Ubuntu 26.04, Docker) uses the nf_tables backend: a legacy iptables would put the
# bans in a table the host never looks at
docker exec "$C" iptables -V | grep -q '(nf_tables)' || fail "iptables backend is not nf_tables: $(docker exec "$C" iptables -V)"
echo "OK: $(docker exec "$C" iptables -V)"

# -- 5. what f2b-api.py parses -------------------------------------------------------------------
st=$(docker exec "$C" fail2ban-client status)
echo "$st" | grep -qE 'Jail list:.*\bsshd\b' || { echo "$st"; fail "status: no 'Jail list: … sshd'"; }
docker exec "$C" fail2ban-client banned | docker exec -i "$C" python3 -c '
import ast, sys
b = {j: ips for d in ast.literal_eval(sys.stdin.read()) for j, ips in d.items()}
assert "198.51.100.7" in b["sshd"], b' || fail "banned: not a Python literal with sshd → [198.51.100.7]"
docker exec "$C" fail2ban-client set sshd addignoreip 192.0.2.50 >/dev/null || fail "addignoreip"
docker exec "$C" fail2ban-client get sshd ignoreip | grep -qE '^[|`]- 192\.0\.2\.50$' \
  || { docker exec "$C" fail2ban-client get sshd ignoreip; fail "get ignoreip: no '|- 192.0.2.50' line"; }
docker exec "$C" fail2ban-client set sshd delignoreip 192.0.2.50 >/dev/null || fail "delignoreip"
[ "$(docker exec "$C" fail2ban-client unban 198.51.100.7)" = 1 ] || fail "unban did not answer 1"
docker exec "$C" fail2ban-client reload >/dev/null || fail "reload"
echo "OK: status / banned / addignoreip / get ignoreip / delignoreip / unban / reload as f2b-api.py expects"

# -- 6. tools --------------------------------------------------------------------------------------
docker exec "$C" curl --version >/dev/null || fail "curl missing"
docker exec "$C" python3 -c 'import ast, hmac, ipaddress, json, re, subprocess, threading, urllib.request, http.server' \
  || fail "python3 stdlib modules of f2b-api.py"
docker exec "$C" sh -c 'date +%u | grep -qE "^[1-7]$" && echo "1.2.3.4/24 x" | grep -Eo "^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+(/[0-9]+)?" | grep -q 1.2.3.4/24' \
  || fail "busybox date/grep as the start script uses them"
echo "OK: curl, python3 modules, date/grep"

docker rm -f "$C" >/dev/null; rm -rf "$T"
echo "All smoke tests passed"
