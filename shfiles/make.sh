#!/usr/bin/env sh
set -e
cd "$(dirname "$0")/.."
# Clear the cached simulation-only package list for a full workspace build.
catkin_make -DCATKIN_WHITELIST_PACKAGES="" -DCMAKE_BUILD_TYPE=Release "$@"
