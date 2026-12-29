#!/usr/bin/env bash
set -eo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
c++ -std=c++14 -Isrc/planner/plan_env/include tests/depth_sampling.cpp -o "$tmp/depth"
"$tmp/depth"
echo 'Depth sampling checks passed'
ctrl=src/realflight_modules/px4ctrl/src
c++ -std=c++14 -I"$ctrl" -Isrc/utils/uav_utils/include -Idevel/include -I/usr/include/eigen3 \
    tests/rc_input.cpp "$ctrl/input.cpp" $(pkg-config --cflags --libs roscpp) -o "$tmp/rc"
"$tmp/rc"
echo 'RC input checks passed'
