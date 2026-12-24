#!/bin/sh
# Starts the image and waits for the fail2ban server to answer: proves the entrypoint and the
# upgraded packages (python, sqlite, iptables) still work together.
set -u
IMG=$1
docker run -d --name f2b-smoke --cap-add NET_ADMIN --cap-add NET_RAW "$IMG" >/dev/null || exit 1
for _ in $(seq 1 30); do
  if docker exec f2b-smoke fail2ban-client ping 2>/dev/null | grep -q pong; then
    echo "OK: fail2ban-client ping → pong"
    docker exec f2b-smoke fail2ban-client version
    docker rm -f f2b-smoke >/dev/null
    exit 0
  fi
  sleep 2
done
echo "FAIL: no pong after 60s"; docker logs f2b-smoke; docker rm -f f2b-smoke >/dev/null
exit 1
