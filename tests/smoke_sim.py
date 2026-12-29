#!/usr/bin/env python3
"""Check the CPU planning demo on its own loopback ROS master (ROS 1 Noetic)."""
import math
import os
import signal
import socket
import subprocess
import threading
import time


def check():
    import rospy
    from geometry_msgs.msg import PoseStamped
    from nav_msgs.msg import Odometry
    from quadrotor_msgs.msg import PositionCommand
    from sensor_msgs.msg import PointCloud2
    from traj_utils.msg import Bspline

    rospy.init_node("planning_smoke", anonymous=True)
    goal = rospy.Publisher("/move_base_simple/goal", PoseStamped, queue_size=1, latch=True)
    trajectory = threading.Event()
    command = threading.Event()

    def on_command(msg):
        if all(math.isfinite(v) for v in (msg.position.x, msg.position.y, msg.position.z)):
            command.set()

    rospy.Subscriber("/drone_0_planning/bspline", Bspline, lambda msg: trajectory.set() if msg.pos_pts else None)
    rospy.Subscriber("/drone_0_planning/pos_cmd", PositionCommand, on_command)
    cloud = rospy.wait_for_message("/map_generator/global_cloud", PointCloud2, timeout=30)
    if not cloud.width:
        raise RuntimeError("Empty map")
    odom = rospy.wait_for_message("/drone_0_visual_slam/odom", Odometry, timeout=20)
    # Stay near the initial position, outside the random obstacle region.
    target = PoseStamped()
    target.header.frame_id = "world"
    target.header.stamp = rospy.Time.now()
    target.pose.position.x = odom.pose.pose.position.x
    target.pose.position.y = odom.pose.pose.position.y + 2.0
    target.pose.orientation.w = 1.0
    time.sleep(1)
    goal.publish(target)
    if not trajectory.wait(20) or not command.wait(10):
        raise RuntimeError("Missing B-spline or finite position command")
    print("Received map, simulated odometry, B-spline and position command.")


def run_isolated(args, test):
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    os.environ.pop("ROS_HOSTNAME", None)
    os.environ.pop("ROS_NAMESPACE", None)
    os.environ.update(ROS_MASTER_URI=f"http://127.0.0.1:{port}", ROS_IP="127.0.0.1")
    launch = subprocess.Popen(["roslaunch", "-p", str(port)] + args, start_new_session=True)
    try:
        for _ in range(100):
            if launch.poll() is not None:
                raise RuntimeError("roslaunch stopped")
            try:
                with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                    break
            except OSError:
                time.sleep(0.1)
        else:
            raise RuntimeError("ROS master did not start")
        test()
    finally:
        if launch.poll() is None:
            launch.send_signal(signal.SIGINT)
            try:
                launch.wait(timeout=15)
            except subprocess.TimeoutExpired:
                os.killpg(launch.pid, signal.SIGKILL)
                launch.wait()


if __name__ == "__main__":
    run_isolated(["ego_planner", "single_run_in_sim.launch", "rviz:=false", "seed:=1"], check)
