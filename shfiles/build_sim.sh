#!/usr/bin/env bash
# Build the planner and its CPU simulator without PX4, VINS or a camera SDK.
set -eo pipefail
cd "$(dirname "$0")/.."
if [[ -z "${ROS_DISTRO:-}" ]] || ! command -v catkin_make >/dev/null; then
    echo "Source the ROS 1 Noetic setup.bash before building." >&2
    exit 1
fi
packages="cmake_utils;quadrotor_msgs;pose_utils;traj_utils;plan_env;path_searching;bspline_opt;ego_planner;map_generator;poscmd_2_odom;odom_visualization;local_sensing_node"
if [[ "$WITH_PX4CTRL" == 1 ]]; then
    packages+=";uav_utils;px4ctrl"
fi
if [[ "$WITH_VINS" == 1 ]]; then
    packages+=";camera_models;vins"
fi
catkin_make -j"${JOBS:-2}" -DCATKIN_WHITELIST_PACKAGES="$packages" -DCMAKE_BUILD_TYPE=Release "$@"
