FROM ubuntu:20.04
ENV DEBIAN_FRONTEND=noninteractive
ENV LANG=C.UTF-8
ENV LC_ALL=C.UTF-8

# ── Core tools + ROS Noetic repo ────────────────────────────────────────────
RUN apt-get update && apt-get install -y --no-install-recommends \
    git curl ca-certificates gnupg sudo \
    build-essential cmake pkg-config \
    python3 python3-pip \
    && sh -c 'echo "deb http://packages.ros.org/ros/ubuntu focal main" > /etc/apt/sources.list.d/ros-latest.list' \
    # TODO: apt-key is deprecated; migrate to /etc/apt/keyrings + signed-by= when upgrading past focal
    && curl -s https://raw.githubusercontent.com/ros/rosdistro/master/ros.asc | apt-key add - \
    && rm -rf /var/lib/apt/lists/*

# ── C++ libs + Ceres + ROS Noetic packages ──────────────────────────────────
RUN apt-get update && apt-get install -y --no-install-recommends \
    libopenblas-dev libeigen3-dev libarmadillo-dev \
    libgflags-dev libgoogle-glog-dev libgtest-dev \
    liblapack-dev libsuitesparse-dev libcxsparse3 \
    libceres-dev \
    ros-noetic-ros-base \
    ros-noetic-catkin \
    ros-noetic-message-generation ros-noetic-message-runtime \
    ros-noetic-nav-msgs ros-noetic-geometry-msgs \
    ros-noetic-sensor-msgs ros-noetic-std-msgs \
    ros-noetic-visualization-msgs ros-noetic-tf ros-noetic-tf2-ros \
    ros-noetic-nodelet ros-noetic-cv-bridge ros-noetic-image-transport \
    ros-noetic-pcl-ros ros-noetic-pcl-conversions \
    ros-noetic-rviz \
    ros-noetic-ddynamic-reconfigure \
    ros-noetic-mavros \
    ros-noetic-roslint \
    ros-noetic-rosbridge-suite \
    xvfb x11vnc novnc websockify fluxbox \
    && rm -rf /var/lib/apt/lists/*

# ── Optional: Intel RealSense SDK (set --build-arg REALSENSE=ON to enable) ──
ARG REALSENSE=OFF
RUN if [ "$REALSENSE" = "ON" ]; then \
    # TODO: apt-key is deprecated; migrate to /etc/apt/keyrings + signed-by= when upgrading past focal
    apt-key adv --keyserver keyserver.ubuntu.com --recv-key F6E65AC044F831AC80A06380C8B3A55A6F3EFCDE \
    && sh -c 'echo "deb https://librealsense.intel.com/Debian/apt-repo focal main" > /etc/apt/sources.list.d/realsense.list' \
    && apt-get update && apt-get install -y --no-install-recommends librealsense2-dev \
    && rm -rf /var/lib/apt/lists/*; \
    fi

# ── Catkin workspace ────────────────────────────────────────────────────────
RUN mkdir -p /catkin_ws/src

# ── Entrypoint ──────────────────────────────────────────────────────────────
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

WORKDIR /catkin_ws

ENTRYPOINT ["/entrypoint.sh"]
CMD ["/bin/bash"]
