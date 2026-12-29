#!/usr/bin/env sh
# Optional CPU configuration only. Serial access is managed by the host.
set -eu
sudo cpufreq-set -g performance
