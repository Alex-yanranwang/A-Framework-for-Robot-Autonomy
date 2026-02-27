#!/bin/bash
set -e

# Source ROS environment
source /opt/ros/noetic/setup.bash

# Source catkin workspace if it has been built
if [ -f /catkin_ws/devel/setup.bash ]; then
    source /catkin_ws/devel/setup.bash
fi

exec "$@"
