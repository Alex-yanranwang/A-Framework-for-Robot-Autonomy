FROM ubuntu:20.04
ENV DEBIAN_FRONTEND=noninteractive
ENV LANG=C.UTF-8
ENV LC_ALL=C.UTF-8

# ── Core build tools ────────────────────────────────────────────────────────
RUN apt-get update && apt-get install -y --no-install-recommends \
    git curl ca-certificates gnupg \
    build-essential cmake pkg-config \
    python3 python3-pip \
    sudo \
    && rm -rf /var/lib/apt/lists/*

# ── ROS Noetic repo ─────────────────────────────────────────────────────────
RUN sh -c 'echo "deb http://packages.ros.org/ros/ubuntu focal main" > /etc/apt/sources.list.d/ros-latest.list' \
    && curl -s https://raw.githubusercontent.com/ros/rosdistro/master/ros.asc | apt-key add -

# ── C++ libs for A-Framework ────────────────────────────────────────────────
RUN apt-get update && apt-get install -y --no-install-recommends \
    libopenblas-dev libeigen3-dev libarmadillo-dev \
    libgflags-dev libgoogle-glog-dev libgtest-dev \
    liblapack-dev libsuitesparse-dev libcxsparse3 \
    && rm -rf /var/lib/apt/lists/*

# ── Ceres Solver (required by VINS-Fusion) ──────────────────────────────────
RUN apt-get update && apt-get install -y --no-install-recommends libceres-dev \
    && rm -rf /var/lib/apt/lists/*

# ── ROS Noetic packages ─────────────────────────────────────────────────────
RUN apt-get update && apt-get install -y --no-install-recommends \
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
    && rm -rf /var/lib/apt/lists/*

# ── Python deps (CPU-only PyTorch) ──────────────────────────────────────────
COPY src/consdred_smpc_ros/requirements.txt /tmp/
RUN pip3 install --no-cache-dir 'typing-extensions<4.13' \
    && pip3 install --no-cache-dir torch==2.4.1 --index-url https://download.pytorch.org/whl/cpu \
    && grep -v '^torch' /tmp/requirements.txt | pip3 install --no-cache-dir -r /dev/stdin

# ── Non-root user ───────────────────────────────────────────────────────────
RUN useradd -m -s /bin/bash -G sudo dev \
    && echo "dev ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers

# ── Catkin workspace ────────────────────────────────────────────────────────
RUN mkdir -p /catkin_ws/src && chown -R dev:dev /catkin_ws

# ── Entrypoint ──────────────────────────────────────────────────────────────
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

USER dev
WORKDIR /catkin_ws

ENTRYPOINT ["/entrypoint.sh"]
CMD ["/bin/bash"]
