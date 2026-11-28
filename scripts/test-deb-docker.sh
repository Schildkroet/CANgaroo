#!/bin/bash
#
# Tests that a CANgaroo .deb installs, starts and removes cleanly on the latest
# Ubuntu release and the two latest LTS releases, each in a throwaway Docker
# container. Nothing is installed on this machine.
#
# Usage:
#   scripts/test-deb-docker.sh [-i IMAGE]... [-v] [PACKAGE.deb]
#
#   PACKAGE.deb   the package to test; default: the newest ./*.deb
#   -i IMAGE      a Docker image to test on (repeatable); replaces the default
#                 list. Also: CANGAROO_TEST_IMAGES="ubuntu:24.04 debian:13"
#   -v            show the output of the passing tests as well
#   -h            this help
#
# Per image the script
#   1. installs the package with apt, which resolves its dependencies,
#   2. checks that every library of the program is found,
#   3. starts cangaroo for a few seconds on the offscreen Qt platform,
#   4. removes and purges the package and checks that the program is gone.
#
# The default images are "ubuntu:rolling" (the latest release, an LTS or not)
# and the two newest LTS releases. Update the LTS tags below when a new LTS
# comes out (every two years, in April).
#
# Environment:
#   DOCKER   the docker command; default "docker". Use DOCKER="sudo docker" if
#            your user may not talk to the Docker daemon.
#
# Exit status: the number of images that failed.

set -u

DOCKER=${DOCKER:-docker}

# Latest release, then the two latest LTS releases.
DEFAULT_IMAGES="ubuntu:rolling ubuntu:26.04 ubuntu:24.04"

usage()
{
    sed -n '/^# Tests that/,/^$/p' "$0" | sed 's/^# \{0,1\}//'
}

images=()
verbose=0
deb=""

while [ $# -gt 0 ]; do
    case "$1" in
        -i) [ $# -ge 2 ] || { echo "-i needs an image name" >&2; exit 2; }
            images+=("$2"); shift 2 ;;
        -v) verbose=1; shift ;;
        -h|--help) usage; exit 0 ;;
        -*) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
        *)  [ -z "$deb" ] || { echo "only one package can be tested" >&2; exit 2; }
            deb="$1"; shift ;;
    esac
done

if [ ${#images[@]} -eq 0 ]; then
    # shellcheck disable=SC2206  # word splitting of the list is intended
    images=(${CANGAROO_TEST_IMAGES:-$DEFAULT_IMAGES})
fi

if [ -z "$deb" ]; then
    deb=$(ls -t ./*.deb 2>/dev/null | head -1)
    if [ -z "$deb" ]; then
        echo "No package given and no ./*.deb found." >&2
        exit 2
    fi
fi

if [ ! -f "$deb" ]; then
    echo "Package not found: $deb" >&2
    exit 2
fi
deb=$(cd "$(dirname "$deb")" && pwd)/$(basename "$deb")

# shellcheck disable=SC2086  # $DOCKER may be "sudo docker"
if ! $DOCKER version >/dev/null 2>&1; then
    echo "Cannot talk to Docker (\`$DOCKER version\` failed)." >&2
    exit 2
fi

# What runs inside the container. The package is mounted read-only.
read -r -d '' TEST_SCRIPT <<'EOF'
export DEBIAN_FRONTEND=noninteractive
fail() { echo "FAIL: $*"; exit 1; }

. /etc/os-release
echo "System: $PRETTY_NAME"

pkg=$(dpkg-deb -f /pkg/cangaroo-test.deb Package 2>/dev/null)
[ -n "$pkg" ] || pkg=cangaroo
echo "Package: $pkg $(dpkg-deb -f /pkg/cangaroo-test.deb Version 2>/dev/null)"

echo "--- 1. install"
apt-get update -qq || fail "apt-get update"
apt-get install -y -qq /pkg/cangaroo-test.deb || fail "the package does not install"
command -v cangaroo >/dev/null || fail "no cangaroo in the PATH after the install"

echo "--- 2. libraries"
missing=$(ldd "$(command -v cangaroo)" 2>&1 | grep 'not found')
[ -z "$missing" ] || fail "libraries not found:
$missing"
echo "all libraries found"

echo "--- 3. start"
export QT_QPA_PLATFORM=offscreen
timeout 8 cangaroo >/tmp/cangaroo-start.log 2>&1
rc=$?
# 124: still running when the timeout stopped it, which is what we want.
if [ $rc -ne 124 ]; then
    tail -n 20 /tmp/cangaroo-start.log
    fail "cangaroo did not keep running (exit status $rc)"
fi
echo "cangaroo ran for 8 seconds"

echo "--- 4. remove and purge"
# No conffiles, so "remove" already drops the package completely: purge it
# directly instead of removing first.
apt-get purge -y -qq "$pkg" || fail "apt-get purge"
# Step 3 ran cangaroo, so bash has its path hashed.
hash -r
command -v cangaroo >/dev/null && fail "cangaroo is still in the PATH after the removal"
[ ! -e /usr/share/polkit-1/rules.d/10-cangaroo-socketcan.rules ] || fail "polkit rule left behind after the purge"
echo "removed cleanly"
echo "PASS"
EOF

passed=()
failed=()

for image in "${images[@]}"; do
    echo
    echo "=== $image"
    # shellcheck disable=SC2086
    if ! $DOCKER pull -q "$image" >/dev/null; then
        echo "    could not pull the image"
        failed+=("$image (image not found)")
        continue
    fi

    # shellcheck disable=SC2086
    out=$($DOCKER run --rm -v "$deb":/pkg/cangaroo-test.deb:ro "$image" \
          bash -c "$TEST_SCRIPT" 2>&1)
    rc=$?

    if [ $rc -eq 0 ]; then
        passed+=("$image")
        [ $verbose -eq 1 ] && echo "$out" | sed 's/^/    /'
        echo "    PASS"
    else
        failed+=("$image")
        echo "$out" | sed 's/^/    /'
    fi
done

echo
echo "=== Summary for $(basename "$deb")"
for i in "${passed[@]}"; do echo "  PASS  $i"; done
for i in "${failed[@]}"; do echo "  FAIL  $i"; done

exit ${#failed[@]}
