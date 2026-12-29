FROM osrf/ros:noetic-desktop-full-focal
SHELL ["/bin/bash", "-c"]
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    build-essential libarmadillo-dev ros-noetic-cmake-modules ros-noetic-mavros-msgs \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /opt/autonomy
COPY src/planner src/planner
COPY src/uav_simulator src/uav_simulator
COPY src/utils src/utils
COPY src/realflight_modules/px4ctrl src/realflight_modules/px4ctrl
COPY shfiles/build_sim.sh shfiles/
RUN source /opt/ros/noetic/setup.bash && WITH_PX4CTRL=1 bash shfiles/build_sim.sh
COPY tests tests
RUN source devel/setup.bash && bash tests/check_inputs.sh
CMD ["bash", "-c", "source devel/setup.bash && python3 tests/smoke_sim.py"]
