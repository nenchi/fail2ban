# fail2ban

[crazymax/fail2ban](https://github.com/crazy-max/docker-fail2ban) with current Alpine packages:
`FROM crazymax/fail2ban` + `apk upgrade`, rebuilt every Sunday. Upstream publishes a new image only with
a new fail2ban release, so Alpine security fixes would otherwise wait for months.

Image: `ghcr.io/nenchi/fail2ban:X.Y.Z` (+ `latest`). Usage and configuration: as upstream.

## Releases

`.github/workflows/build.yml` builds without cache, runs `tests/smoke.sh` (server answers `fail2ban-client ping`),
then compares the image's package list with `packages.txt` of the last release:

- changed (Alpine fixes, or a Renovate bump of the base image merged) → patch release `vX.Y.Z+1`:
  commit `VERSION` + `packages.txt`, tag, GitHub Release listing the updated packages, push the tested image
- unchanged → nothing

Pull requests only build and test. A minor/major version: set `VERSION` by hand, the next run releases it.
