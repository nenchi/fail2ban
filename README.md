# fail2ban

[crazymax/fail2ban](https://github.com/crazy-max/docker-fail2ban) with current Alpine packages:
`FROM crazymax/fail2ban` + `apk upgrade`, rebuilt every Sunday. Upstream publishes a new image only with
a new fail2ban release, so Alpine security fixes would otherwise wait for months.

Image: `ghcr.io/nenchi/fail2ban:X.Y.Z` (+ `latest`). Usage and configuration: as upstream.

## Host requirements

Built and tested for an Ubuntu 26.04 Docker host (OpenSSH 10, rsyslog ISO timestamps in `/var/log/auth.log`).

- `network_mode: host` + `cap_add: [NET_ADMIN, NET_RAW]`: bans are firewall rules on the host itself
- iptables backend `nf_tables`, same as the host (tested): a legacy-backend image would write bans to a table
  the host never evaluates
- kernel modules `ip_set` and `ip_set_hash_net` loaded on the host (`/etc/modules-load.d/`): the container can't
  load them, and without them the abuseipdb ipset fails (`set type not supported`)
- auth.log mounted as a directory (`/var/log:/host-log:ro`), not as a single file: logrotate's new file would
  stay invisible behind a file mount

## Tests (`tests/smoke.sh`, a failure blocks the release)

What the NAS setup (traefik repo: `start-with-ignore.sh`, `f2b-api.py`, sshd jail) relies on:
- stock `sshd` filter matches Ubuntu 26.04 / OpenSSH 10 `auth.log` lines (`sshd-session`)
- 6 failed logins in a log → ban → iptables rule; iptables backend stays `nf_tables` like the host
- ipset create/flush/add/del/swap/destroy + `iptables --match-set` (abuseipdb blocklist)
- `fail2ban-client` output parsed by `f2b-api.py`: status, banned, get/add/delignoreip, unban, reload
- curl, the python3 stdlib modules of `f2b-api.py`, busybox `date`/`grep`

## Releases

`.github/workflows/build.yml` builds without cache, runs `tests/smoke.sh`, then compares the image's package list with `packages.txt` of the last release:

- changed (Alpine fixes, or a Renovate bump of the base image merged) → patch release `vX.Y.Z+1`:
  commit `VERSION` + `packages.txt`, tag, GitHub Release listing the updated packages, push the tested image
- unchanged → nothing

Pull requests only build and test. A minor/major version: set `VERSION` by hand, the next run releases it.
