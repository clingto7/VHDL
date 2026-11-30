#!/bin/zsh
# Host-side wrapper: run one headless Diamond synthesis in Docker.
#   ./run-synth.sh [exp2|exp3]      (default exp2)
# Prereqs (see README.md):
#   - image built:    ./build-image.sh        (needs rpm/ first)
#   - license file:   license/license.dat     (node-locked to container MAC)
# Output: out/ next to this script, contains .jed/.bit + reports.
#
# The in-image build.tcl opens /work/project/exp2.ldf (the path is baked into
# the image; changing it would require an image rebuild), so every experiment's
# .ldf is mounted AT that same container path - only the host-side file differs.
set -uo pipefail
# Resolve absolutely BEFORE cd: "$0" stays relative to the caller's cwd, and a
# second relative dirname after the cd below would double the path (seen live:
# REPO came out empty and Docker refused the mounts).
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
cd "$SCRIPT_DIR"

MAC=00:0c:29:d5:14:8e
IMG=diamond-mxo2

EXP=${1:-exp2}
case $EXP in
  exp2) PROJ=code/exp2_pwm_breathing_led ;;
  exp3) PROJ=code/exp3_traffic_light ;;
  exp1) PROJ=code/exp1_key_input ;;
  exp5) PROJ=code/exp5_piano ;;
  *) echo "unknown experiment "$EXP" (exp1 | exp2 | exp3 | exp5)" >&2; exit 2 ;;
esac

if ! docker image inspect "$IMG" >/dev/null 2>&1; then
  echo "image $IMG missing - run ./build-image.sh first" >&2
  exit 1
fi

mkdir -p out license
if [ ! -f license/license.dat ]; then
  echo "WARNING: license/license.dat missing - build will fail at synthesis" >&2
fi

REPO=$(cd "$SCRIPT_DIR/../.." && pwd)

docker run --rm --platform linux/amd64 \
  --mac-address="$MAC" \
  -v "$(pwd)/$EXP.ldf":/work/project/exp2.ldf:ro \
  -v "$(pwd)/Strategy1.sty":/work/project/Strategy1.sty:ro \
  -v "$REPO/$PROJ/src":/work/project/src:ro \
  -v "$REPO/$PROJ/constraints":/work/project/constraints:ro \
  -v "$(pwd)/license":/work/license:ro \
  -v "$(pwd)/out":/work/out \
  "$IMG" /opt/build.sh

echo "== artifacts =="
ls -la out/ 2>/dev/null
