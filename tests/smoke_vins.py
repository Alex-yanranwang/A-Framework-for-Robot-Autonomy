#!/usr/bin/env python3
"""Verify the bundled configuration can start VINS with no camera or FCU."""
import os
from pathlib import Path
import tempfile
import time

from smoke_sim import run_isolated


def check():
    import rospy
    rospy.init_node("vins_smoke", anonymous=True)
    result = Path.home() / "vins_output" / "stamped_traj_estimate.txt"
    for _ in range(100):
        if result.is_file() and "/vins_fusion/imu_propagate" in dict(rospy.get_published_topics()):
            print("VINS accepted the stereo config and advertised odometry.")
            return
        time.sleep(0.1)
    raise RuntimeError("VINS failed to initialise")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as home:
        os.environ["HOME"] = home
        run_isolated(["vins", "fast_drone_250.launch"], check)
