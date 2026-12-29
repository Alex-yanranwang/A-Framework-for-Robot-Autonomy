# A Framework for Robot Autonomy

[![Autonomy checks](https://github.com/Alex-yanranwang/A-Framework-for-Robot-Autonomy/actions/workflows/checks.yml/badge.svg?branch=main)](https://github.com/Alex-yanranwang/A-Framework-for-Robot-Autonomy/actions/workflows/checks.yml)

A ROS 1 workspace for studying quadrotor navigation, from stereo visual–inertial odometry to local trajectory planning and tracking. Start with the CPU demo to explore how the planner responds to a new goal in a cluttered map. No camera, flight controller or GPU is needed.

[Run the demo](#run-the-demo) · [Hardware and calibration](docs/hardware.md) · [Validation](#what-the-tests-cover) · [Research and attribution](#research-and-attribution)

> [!WARNING]
> The flight modules are research code. Automatic arming is disabled in the supplied controller configuration. The tests do not establish flight readiness. Keep aircraft disconnected from the simulation ROS master.

## Run the demo

### Headless Docker test

Use a Linux AMD64 Docker environment. The [Dockerfile](Dockerfile) builds the CPU demo, the controller and the stereo estimator in a ROS Noetic desktop image. The tests use isolated ROS masters and require no device access.

```bash
git clone https://github.com/Alex-yanranwang/A-Framework-for-Robot-Autonomy.git
cd A-Framework-for-Robot-Autonomy
docker build -t autonomy-test .
docker run --rm --network none autonomy-test
```

The planning test sends a goal and waits for a map, simulated odometry, a B-spline and a finite position command. The container exits with a nonzero status if a check fails.

### Interactive RViz demo

For an existing Ubuntu 20.04 installation with ROS Noetic Desktop Full and a working package repository, run these commands from the repository root. [ROS Noetic reached end of life on 31 May 2025](https://index.ros.org/r/ros/). We keep this environment for reproducibility.

```bash
source /opt/ros/noetic/setup.bash
sudo apt-get update
sudo apt-get install build-essential libarmadillo-dev ros-noetic-cmake-modules
bash shfiles/build_sim.sh
source devel/setup.bash
roslaunch ego_planner single_run_in_sim.launch seed:=1
```

In RViz, select **2D Nav Goal** (G), then click and drag in free space. Start near the initial position at (−15, 0). The manual goal callback uses a fixed height of 1 m. To repeat the test without a display, close the demo and run `python3 tests/smoke_sim.py` in the sourced workspace.

The map seed defaults to 1. Use a different nonnegative integer to change the forest or `seed:=-1` to sample a random seed. Compare maps using the same build and standard library. Pass `rviz:=false` for a headless launch. Use `JOBS=1 bash shfiles/build_sim.sh` on memory-constrained machines.

## How the data flows

```mermaid
flowchart LR
    subgraph Demo["CPU planning demo"]
        Forest["Seeded forest"] --> Cloud["Local point cloud"]
        Cmd["Position command"] --> Fake["Ideal odometry"]
    end
    subgraph Sensors["Hardware or recorded inputs"]
        Stereo["Stereo IR + IMU"] --> VINS["VINS-Fusion"]
        Depth["Depth image"]
    end
    Cloud --> Grid["Occupancy grid"]
    Fake --> Grid
    Depth --> Grid
    VINS --> Grid
    Grid --> Plan["EGO local planner"]
    Goal["RViz goal or waypoints"] --> Plan
    Plan --> Spline["B-spline trajectory"]
    Spline --> Server["Trajectory server"]
    Server --> Cmd
    Cmd --> Ctrl["px4ctrl"]
    VINS --> Ctrl
    Ctrl --> PX4["MAVROS / PX4"]
```

The diagram shows two alternative input paths. In the [default simulation](src/planner/plan_manage/launch/simulator.xml), [poscmd_2_odom](src/uav_simulator/fake_drone/src/poscmd_2_odom.cpp) copies commanded position and velocity into odometry. This makes the demo useful for evaluating planning behavior. Tracking error needs an independent dynamics model or recorded measurements.

| Component | Entry point | Role |
| --- | --- | --- |
| Perception | [VINS launch](src/realflight_modules/VINS-Fusion/vins_estimator/launch/fast_drone_250.launch) | Stereo and IMU estimation using a configurable calibration file |
| Mapping | [Grid map](src/planner/plan_env/src/grid_map.cpp) | Point clouds in the CPU demo, synchronized depth and odometry in the hardware example |
| Planning | [Planner manager](src/planner/plan_manage/src/planner_manager.cpp) | Grid A* search, B-spline optimization and replanning |
| Trajectory sampling | [Trajectory server](src/planner/plan_manage/src/traj_server.cpp) | Position, velocity, acceleration and yaw commands |
| Tracking | [Controller](src/realflight_modules/px4ctrl/src/controller.cpp) · [State machine](src/realflight_modules/px4ctrl/src/PX4CtrlFSM.cpp) | Attitude and thrust references, mode transitions and input checks |

## What the tests cover

| Check | Evidence | Limit |
| --- | --- | --- |
| [Depth samples](tests/depth_sampling.cpp) | A valid 1 m sample stays at 1 m next to missing data. Tests also cover borders, non-unit stride and wider rows. | No camera noise or calibration validation |
| [RC inputs](tests/rc_input.cpp) | 32 combinations of centered and displaced sticks, dead-zone boundaries, invalid and short frames | Assumes the supplied channel mapping |
| [Controller with a mock FCU](tests/mock_controller.py) | Mode refusal, missing confirmation, arming denial and loss of RC, IMU or odometry feedback | No PX4 firmware or vehicle dynamics |
| [VINS startup](tests/smoke_vins.py) | Bundled YAML loads, output file opens and the odometry topic is advertised | Requires synchronized sensor data to assess drift |
| [Planner smoke test](tests/smoke_sim.py) | A goal produces a trajectory and a finite command | No collision-rate or tracking benchmark |

The [workflow](.github/workflows/checks.yml) runs these checks on GitHub Actions. The camera driver, MAVROS connection, flight firmware and additional third-party packages are outside the Docker build. See the [hardware notes](docs/hardware.md) before working with those components.

## Research and attribution

The default planner uses [EGO-Planner](https://doi.org/10.1109/LRA.2020.3047728) and the estimator is based on [VINS-Fusion](https://github.com/HKUST-Aerial-Robotics/VINS-Fusion). This workspace also includes code from [RealSense ROS](https://github.com/realsenseai/realsense-ros) and other upstream projects. Retain their notices and check the license for each component.

[KinoJGM](https://doi.org/10.1109/ICRA46639.2022.9812352) is related research on planning and tracking under aerodynamic disturbances. Its [dedicated implementation](https://github.com/Alex-yanranwang/Imperial-KinoJGM) is separate. The default demo here uses grid A* and B-splines. The moving-object predictor and its optimization cost are disabled in this configuration.

For publications, cite the methods you used and record the repository commit, launch arguments, seed and calibration. See [citation metadata](CITATION.cff) and [BibTeX](docs/references.bib).
