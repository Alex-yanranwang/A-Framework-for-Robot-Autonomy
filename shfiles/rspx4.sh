#!/usr/bin/env sh
# Launch sensors and odometry only. ROS launch manages all child processes.
set -eu
port=${FCU_PORT:-/dev/ttyACM0}
if [ ! -c "$port" ] || [ ! -r "$port" ] || [ ! -w "$port" ]; then
    echo "Check FCU_PORT and serial device permissions for $port (group or udev rule)." >&2
    exit 1
fi
exec roslaunch "$(dirname "$0")/rspx4.launch" "fcu_port:=$port" "$@"
