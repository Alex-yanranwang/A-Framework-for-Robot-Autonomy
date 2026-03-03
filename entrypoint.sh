#!/bin/bash
set -e

# Source ROS environment
source /opt/ros/noetic/setup.bash

# Ignore packages whose SDKs are not installed
if ! dpkg -s librealsense2-dev >/dev/null 2>&1; then
    for pkg in realsense2_camera realsense2_description; do
        dir=$(find /catkin_ws/src -type d -name "$pkg" 2>/dev/null | head -1)
        [ -n "$dir" ] && touch "$dir/CATKIN_IGNORE" 2>/dev/null || true
    done
fi

# Source catkin workspace if it has been built
if [ -f /catkin_ws/devel/setup.bash ]; then
    source /catkin_ws/devel/setup.bash
fi

exec "$@"
