#!/bin/bash
# Decides whether the tested image is a new release. Input: packages.new (`apk info -v`, sorted).
# - tag v$(VERSION) missing                       → release VERSION as is (first release, or set by hand)
# - packages or Dockerfile changed since that tag → bump patch, release
# - else                                          → nothing (no version= output)
# Release = commit VERSION + packages.txt, tag, release-notes.md for the GitHub Release.
set -euo pipefail
V=$(cat VERSION)
if git rev-parse -q --verify "refs/tags/v$V" >/dev/null; then
  if cmp -s packages.new packages.txt && git diff --quiet "v$V" HEAD -- Dockerfile; then
    echo "No change since v$V: nothing to release"; rm -f packages.new; exit 0
  fi
  V=$(awk -F. '{print $1"."$2"."$3+1}' VERSION)
  echo "$V" > VERSION
fi
touch packages.txt
split() { sed 's/^\(.*\)-\([^-]*-r[0-9]*\)$/\1 \2/' "$1" | sort -k1,1; }   # "name ver-rN"
{
  echo "Base: \`$(sed -n 's/^FROM //p' Dockerfile)\` + \`apk upgrade\`"
  if [ -s packages.txt ]; then
    CHANGES=$(join -a2 -e '(new)' -o 0,1.2,2.2 <(split packages.txt) <(split packages.new) \
      | awk '$2 != $3 {print "- " $1 " " $2 " → " $3}')
    echo; echo "## Updated packages"
    echo "${CHANGES:-None: release for a Dockerfile change}"
  fi
} > release-notes.md
mv packages.new packages.txt
git add VERSION packages.txt
git commit -q -m "release: v$V"
git tag "v$V"
echo "Releasing v$V"; cat release-notes.md
echo "version=$V" >> "${GITHUB_OUTPUT:-/dev/null}"
