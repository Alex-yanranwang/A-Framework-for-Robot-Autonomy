# Hardware, calibration and recorded data

[Return to the planning demo](../README.md)

These notes describe the research setup and interface contracts. The CI environment exercises selected ROS nodes with a mock flight controller or without sensors. It has no access to a vehicle. **Keep propellers removed for bench checks. Do not use these notes as an autonomous flight procedure.**

## Reference hardware

| Component | Original setup | What to verify |
| --- | --- | --- |
| Flight controller | Pixhawk 4 / 4 Mini, PX4 FMUv5 | Board ID, output wiring, airframe, RC mapping, firmware compatibility and independently tested failsafes |
| Camera | RealSense D435i on USB 3 | Synchronized rectified IR pair, depth scale, intrinsics for each stream and rigid mounting |
| IMU | Flight controller via MAVROS | Sampling rate, timestamps, frame orientation and offset relative to the camera |
| Frame | [Top and bottom plates](../carbon_board/) | Dimensions, actual mass and propeller clearance for the assembled aircraft |

The [archived firmware](../firmware/px4_fmu-v5_default.px4) identifies itself as PX4 v1.11.0, board 50. Its SHA-256 is `d8f55423783572965604a1037433f53278af38782bf38a3be863c6ffd4cf0373`. This is an identifier for the bundled file, not a recommendation to flash it. The original project reported VINS instability with v1.13. Other flight controllers and firmware combinations require independent verification.

Use the [PX4 safety configuration guide](https://docs.px4.io/v1.12/en/config/safety.html) appropriate to your platform. Keep the safety switch and pre-arm checks in place. The historical `CBRK_IO_SAFETY` override [disables I/O safety](https://github.com/PX4/PX4-Autopilot/blob/v1.11.0/src/lib/circuit_breaker/circuit_breaker_params.c#L70-L82) and has been removed from the setup instructions. Output routing and serial settings depend on the board.

## Prepare the ROS workspace

The [Dockerfile](../Dockerfile) lists the packages used for the planner, px4ctrl, camera models and VINS estimator. The CPU-only build keeps a catkin package whitelist in the build directory. To compile the same selection as CI on a Noetic Desktop Full host, install those development packages and run from the repository root:

```bash
source /opt/ros/noetic/setup.bash
WITH_PX4CTRL=1 WITH_VINS=1 bash shfiles/build_sim.sh
source devel/setup.bash
```

For a physical camera and FCU connection, also check the following dependencies before building the full workspace.

- Install the [RealSense SDK](https://github.com/realsenseai/librealsense) compatible with the bundled ROS 1 wrapper. Its [CMake configuration](../src/realflight_modules/realsense-ros/realsense2_camera/CMakeLists.txt) requests version 2.50.0. Confirm the device streams in `realsense-viewer`. Use one copy of the ROS wrapper.
- Install the ROS 1 MAVROS package, its required GeographicLib datasets and `ros-noetic-ddynamic-reconfigure`. Confirm the MAVROS launch file and its serial URL match your setup. The Docker tests use only the message definitions.
- Keep OpenCV and `cv_bridge` on compatible builds. For Jetson, check the installed JetPack, CUDA and OpenCV versions before rebuilding either package. No Jetson build is verified here.
- The original [source archive](../3rd_party.zip) contains glog and Ceres 2.0.0rc1. SHA-256 is `f015d81ba08f94248b29e2be1f9f4550e2aa0684592efa41b8a1d09250a032bc`. The Docker build uses the distribution packages. Avoid mixing different versions in the same environment.

Run `sh shfiles/make.sh -j2` to clear the whitelist and request the full workspace, then source `devel/setup.bash` again. This also selects optional third-party packages outside CI. Use a dedicated ROS master on a trusted network. On multi-machine setups, check hostname resolution, timestamp synchronization and topic bandwidth before collecting data.

## Check sensor data on the bench

1. Keep the controller disarmed. Verify that your account can read and write the serial device through its device group or a scoped udev rule. The [sensor script](../shfiles/rspx4.sh) checks permissions without changing them.
2. Review the example [stereo/IMU calibration](../src/realflight_modules/VINS-Fusion/config/sysal-robot.yaml). Keep a separate copy of the YAML and the neighboring `left.yaml` and `right.yaml` files for each device. Camera paths resolve relative to the selected YAML.
3. In an isolated bench environment, use `sh shfiles/rspx4.sh` for RealSense, MAVROS and VINS only. The script defaults to `/dev/ttyACM0`. Override `FCU_PORT` in the environment and pass `baud:=...` and `config:=/absolute/path/to/file.yaml` as launch arguments when needed. No planning or flight-control node is started by this script.
4. Verify each stream independently. The original setup targeted about 200 Hz on the flight-controller IMU. Check the actual rate with `rostopic hz /mavros/imu/data_raw` and inspect timestamps for gaps. In PX4 v1.11.0, [the boot script](https://github.com/PX4/PX4-Autopilot/blob/v1.11.0/ROMFS/px4fmu_common/init.d/rcS#L27) reads `etc/extras.txt` from the flight controller's SD card. Editing the companion computer's `/etc` will not configure the FCU.

| Topic | Purpose |
| --- | --- |
| `/camera/infra1/image_rect_raw`, `/camera/infra2/image_rect_raw` | Rectified stereo frames. Inspect both in rqt_image_view. Check exposure, texture and projector artifacts. |
| `/camera/infra1/camera_info`, `/camera/infra2/camera_info` | Obtain the matching rectified intrinsics for each camera. Check resolution and stereo baseline. |
| `/camera/depth/image_rect_raw`, `/camera/depth/camera_info` | Depth and its own projection parameters. The supplied configuration uses 640 × 480 images and 1000 depth units per metre for 16-bit samples. |
| `/mavros/imu/data_raw`, `/mavros/imu/data` | Raw IMU input to VINS and orientation-bearing IMU input to px4ctrl, respectively. |
| `/vins_fusion/imu_propagate`, `/vins_fusion/extrinsic` | Propagated odometry and camera extrinsics used by the hardware mapping path. Confirm data arrives, beyond checking that a topic exists. |

## Calibrate and replay

The [estimator](../src/realflight_modules/VINS-Fusion/vins_estimator/src/estimator/parameters.cpp) reads `body_T_cam0` and `body_T_cam1` from the YAML. Supply rotations and translations in the correct body frame, with translations in metres. Check the transform direction, camera order, intrinsics and time offset. The supplied values are specific to an earlier robot.

With `estimate_extrinsic: 1`, VINS [writes estimates](../src/realflight_modules/VINS-Fusion/vins_estimator/src/utility/visualization.cpp) to `extrinsic_parameter.txt` under `output_path`. The estimator expands the example path `~/vins_output` and creates the final directory if needed. Archive outputs between runs. Validate the estimates across repeated recordings before copying accepted transforms into your own YAML. Editing the generated file does not change the initialization.

The [recording script](../shfiles/record.sh) includes stereo, camera information, depth, IMU, odometry and selected planner and controller topics. Check free disk space and dropped messages. For estimator replay, start an isolated ROS master, run just the VINS node with your recording's calibration, and replay only the input topics. Do not replay recorded commands or old odometry onto a live control network.

```bash
roslaunch vins fast_drone_250.launch config:=/absolute/path/to/your-calibration.yaml
# In another sourced terminal on the same isolated master
rosbag play recording.bag --topics /mavros/imu/data_raw /camera/infra1/image_rect_raw /camera/infra2/image_rect_raw
```

## Planner and controller contracts

- The [hardware launch](../src/planner/plan_manage/launch/single_run_in_exp.launch) uses the package name `ego_planner`. Check map bounds, depth intrinsics, goal height, speed and acceleration for the vehicle. The [mapping parameters](../src/planner/plan_manage/launch/advanced_param_exp.xml) include voxel size, inflation and depth thresholds. Real-world goals require a first valid depth update. A fusion timeout is latched. Check sensor streams and restart the planner before resuming.
- The [controller configuration](../src/realflight_modules/px4ctrl/config/ctrl_param_fpv.yaml) uses `thrust_model/hover_percentage`. `Kp` multiplies position error and `Kv` multiplies velocity error. Body-rate mode is unsupported. Legacy `max_angle` and `low_voltage` fields do not enforce limits in LinearControl. Verify vehicle-level limits and failsafes independently.
- The supplied setup requires RC and defaults to automatic arming disabled. The controller consumes channels 1–4, 5, 6 and 8 and rejects short frames or values outside 800–2200 on those channels. Verify mapping, reversal, dead zones, pilot override and loss-of-signal behavior without propellers.
- OFFBOARD transmission alone does not establish mode entry. The controller waits for [FCU state feedback](https://docs.px4.io/v1.12/en/ros/mavros_offboard) before automatic takeoff. A rejected request, missing confirmation, invalid input or loss of required feedback interrupts the transition. The FCU's configured loss behavior remains essential.
- The [state machine](../src/realflight_modules/px4ctrl/src/PX4CtrlFSM.cpp) rejects an automatic landing request in CMD_CTRL. Verify the transition back to AUTO_HOVER, the separate landing request, ground detection, disarm confirmation and manual takeover in software-in-the-loop and on a propeller-free bench. Never infer switch positions or a safe shutdown from a command being sent.

Before considering flight, validate the complete system on the intended firmware, airframe and sensors with an experienced safety pilot. The headless demo cannot replace those checks.
