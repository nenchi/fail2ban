# crazymax/fail2ban, rebuilt weekly with current Alpine packages: upstream publishes rarely,
# so its Alpine fixes (openssl, curl, busybox, brotli…) would wait months for a new tag.
# Renovate bumps the tag/digest; every change of the image's package list is released as a patch.
FROM crazymax/fail2ban:1.1.1@sha256:34a1e5cc4ac7bb2527b806bcf1c3aa7f747db51930540f648521ba927a58c0bc
# ipset: the NAS start script needs it for the abuseipdb blocklist (else it apk-adds it at every start)
RUN apk upgrade --no-cache && apk add --no-cache ipset
