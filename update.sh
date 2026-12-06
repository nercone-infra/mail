#!/usr/bin/env bash
# Pulls this repository, rebuilds with the newest Debian packages and restarts.
set -euo pipefail

cd "$(dirname "$0")"

echo "> Pull"
git pull --ff-only

echo
echo "> Version Check"
MAIN_HASH=$(curl -fsSL "http://deb.debian.org/debian/dists/trixie/Release" \
    | awk '/^SHA256:/{in_sha=1; next} in_sha && !found && / main\/binary-amd64\/Packages$/{print $1; found=1}')
SECURITY_HASH=$(curl -fsSL "https://security.debian.org/debian-security/dists/trixie-security/Release" \
    | awk '/^SHA256:/{in_sha=1; next} in_sha && !found && / main\/binary-amd64\/Packages$/{print $1; found=1}')
if [ -z "${MAIN_HASH}" ] || [ -z "${SECURITY_HASH}" ]; then
    echo "Failed to determine versions" >&2
    exit 1
fi
TRIXIE_PACKAGES_VERSION="${MAIN_HASH:0:16}-${SECURITY_HASH:0:16}"
echo "Packages (trixie) ${TRIXIE_PACKAGES_VERSION}"
if grep -q '^TRIXIE_PACKAGES_VERSION=' .env; then
    sed -i.bak "s|^TRIXIE_PACKAGES_VERSION=.*|TRIXIE_PACKAGES_VERSION=${TRIXIE_PACKAGES_VERSION}|" .env && rm -f .env.bak
else
    echo "TRIXIE_PACKAGES_VERSION=${TRIXIE_PACKAGES_VERSION}" >> .env
fi

echo
echo "> Build"
docker compose pull --ignore-buildable
docker compose build --pull

echo
echo "> Start"
docker compose up -d
