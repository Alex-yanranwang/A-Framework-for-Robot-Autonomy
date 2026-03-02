#!/usr/bin/env python
"""Fly a predefined trajectory, recording odometry and obstacles to CSV."""

import argparse
import csv
import json
import math
import os
import struct
import sys
import time

import rospy
from geometry_msgs.msg import PoseStamped
from nav_msgs.msg import Odometry
from sensor_msgs.msg import PointCloud2

# ---------------------------------------------------------------------------
# Trajectory generators — return list of (x, y) tuples
# ---------------------------------------------------------------------------

def generate_circle(radius, center_x, center_y, num_points):
    pts = []
    for i in range(num_points):
        theta = 2.0 * math.pi * i / num_points
        pts.append((center_x + radius * math.cos(theta),
                     center_y + radius * math.sin(theta)))
    return pts


def generate_figure8(radius, center_x, center_y, num_points):
    pts = []
    for i in range(num_points):
        t = 2.0 * math.pi * i / num_points
        x = center_x + radius * math.sin(t)
        y = center_y + radius * math.sin(t) * math.cos(t)
        pts.append((x, y))
    return pts


def generate_square(size, center_x, center_y, num_points):
    half = size / 2.0
    corners = [
        (center_x - half, center_y - half),
        (center_x + half, center_y - half),
        (center_x + half, center_y + half),
        (center_x - half, center_y + half),
    ]
    pts = []
    per_side = max(num_points // 4, 1)
    for i in range(4):
        x0, y0 = corners[i]
        x1, y1 = corners[(i + 1) % 4]
        for j in range(per_side):
            frac = j / float(per_side)
            pts.append((x0 + (x1 - x0) * frac, y0 + (y1 - y0) * frac))
    return pts


def generate_line(size, center_x, center_y, num_points):
    half = size / 2.0
    pts = []
    for i in range(num_points):
        frac = i / float(max(num_points - 1, 1))
        pts.append((center_x - half + size * frac, center_y))
    return pts


GENERATORS = {
    "circle": lambda a: generate_circle(a.radius, a.center_x, a.center_y, a.num_points),
    "figure8": lambda a: generate_figure8(a.radius, a.center_x, a.center_y, a.num_points),
    "square": lambda a: generate_square(a.size, a.center_x, a.center_y, a.num_points),
    "line": lambda a: generate_line(a.size, a.center_x, a.center_y, a.num_points),
}

# ---------------------------------------------------------------------------
# Obstacle capture
# ---------------------------------------------------------------------------

def capture_obstacles(results_dir, timeout=5.0):
    """Subscribe to obstacle cloud once, write obstacles.csv."""
    cloud_data = [None]

    def cb(msg):
        cloud_data[0] = msg

    sub = rospy.Subscriber("/map_generator/global_cloud", PointCloud2, cb)
    deadline = time.time() + timeout
    rate = rospy.Rate(10)
    while cloud_data[0] is None and time.time() < deadline and not rospy.is_shutdown():
        rate.sleep()
    sub.unregister()

    if cloud_data[0] is None:
        rospy.logwarn("No obstacle cloud received within %.1fs", timeout)
        return

    msg = cloud_data[0]
    point_step = msg.point_step
    data = msg.data
    n_points = len(data) // point_step

    path = os.path.join(results_dir, "obstacles.csv")
    with open(path, "w") as f:
        writer = csv.writer(f)
        writer.writerow(["x", "y"])
        for i in range(n_points):
            offset = i * point_step
            x, y, z = struct.unpack_from("fff", data, offset)
            if z < 1.5:
                writer.writerow([round(x, 3), round(y, 3)])

    rospy.loginfo("Wrote %s", path)

# ---------------------------------------------------------------------------
# Flight execution
# ---------------------------------------------------------------------------

def fly(args, waypoints, results_dir):
    pub = rospy.Publisher("/move_base_simple/goal", PoseStamped, queue_size=1)

    # Wait for the planner to subscribe before we publish
    rospy.loginfo("Waiting for planner to subscribe to /move_base_simple/goal...")
    deadline = time.time() + 15.0
    while pub.get_num_connections() == 0 and time.time() < deadline and not rospy.is_shutdown():
        rospy.sleep(0.1)
    if pub.get_num_connections() == 0:
        rospy.logerr("No subscribers on /move_base_simple/goal. Is the planner running?")
        return False
    rospy.loginfo("Planner connected.")

    # State
    cur_pos = [None, None, None]
    cur_vel = [None, None, None]
    odom_received = [False]

    def odom_cb(msg):
        p = msg.pose.pose.position
        v = msg.twist.twist.linear
        cur_pos[0], cur_pos[1], cur_pos[2] = p.x, p.y, p.z
        cur_vel[0], cur_vel[1], cur_vel[2] = v.x, v.y, v.z
        odom_received[0] = True

    sub = rospy.Subscriber("/drone_0_visual_slam/odom", Odometry, odom_cb)

    # Wait for first odom
    rospy.loginfo("Waiting for odometry...")
    rate = rospy.Rate(20)
    deadline = time.time() + 15.0
    while not odom_received[0] and time.time() < deadline and not rospy.is_shutdown():
        rate.sleep()
    if not odom_received[0]:
        rospy.logerr("No odometry received. Is the simulation running?")
        sub.unregister()
        return False

    rospy.loginfo("Odometry received. Starting at (%.2f, %.2f)", cur_pos[0], cur_pos[1])

    def send_goal(x, y):
        goal = PoseStamped()
        goal.header.stamp = rospy.Time.now()
        goal.header.frame_id = "world"
        goal.pose.position.x = x
        goal.pose.position.y = y
        goal.pose.position.z = 1.0
        goal.pose.orientation.w = 1.0
        pub.publish(goal)

    def wait_for_waypoint(x, y, thresh, per_wp_timeout):
        wp_deadline = time.time() + per_wp_timeout
        while time.time() < wp_deadline and not rospy.is_shutdown():
            dx = cur_pos[0] - x
            dy = cur_pos[1] - y
            dist = math.sqrt(dx * dx + dy * dy)
            if dist < thresh:
                return True
            rate.sleep()
        return False

    # Transit to first waypoint (not recorded)
    rospy.loginfo("Transiting to first waypoint (%.2f, %.2f)...", waypoints[0][0], waypoints[0][1])
    send_goal(waypoints[0][0], waypoints[0][1])
    if not wait_for_waypoint(waypoints[0][0], waypoints[0][1], args.waypoint_thresh, 60):
        rospy.logwarn("Transit to first waypoint timed out, proceeding anyway")

    # Open odom CSV
    odom_path = os.path.join(results_dir, "odom.csv")
    odom_file = open(odom_path, "w")
    odom_writer = csv.writer(odom_file)
    odom_writer.writerow(["timestamp", "x", "y", "z", "vx", "vy", "vz",
                          "target_x", "target_y", "waypoint_idx"])

    completed = 0
    skipped = 0
    start_time = time.time()
    overall_deadline = start_time + args.timeout

    for idx, (wx, wy) in enumerate(waypoints):
        if time.time() > overall_deadline or rospy.is_shutdown():
            rospy.logwarn("Overall timeout reached at waypoint %d/%d", idx, len(waypoints))
            break

        rospy.loginfo("Waypoint %d/%d: (%.2f, %.2f)", idx + 1, len(waypoints), wx, wy)
        send_goal(wx, wy)

        wp_deadline = time.time() + 30.0
        reached = False
        while time.time() < wp_deadline and time.time() < overall_deadline and not rospy.is_shutdown():
            # Record odom
            if odom_received[0]:
                odom_writer.writerow([
                    round(time.time() - start_time, 4),
                    round(cur_pos[0], 4), round(cur_pos[1], 4), round(cur_pos[2], 4),
                    round(cur_vel[0], 4), round(cur_vel[1], 4), round(cur_vel[2], 4),
                    round(wx, 4), round(wy, 4), idx
                ])
            dx = cur_pos[0] - wx
            dy = cur_pos[1] - wy
            if math.sqrt(dx * dx + dy * dy) < args.waypoint_thresh:
                reached = True
                break
            rate.sleep()

        if reached:
            completed += 1
        else:
            skipped += 1
            rospy.logwarn("Waypoint %d timed out, skipping", idx + 1)

    odom_file.close()
    sub.unregister()

    elapsed = time.time() - start_time
    rospy.loginfo("Flight complete: %d/%d waypoints reached, %d skipped, %.1fs elapsed",
                  completed, len(waypoints), skipped, elapsed)

    # Write meta.json
    meta = {
        "shape": args.shape,
        "radius": args.radius,
        "size": args.size,
        "center_x": args.center_x,
        "center_y": args.center_y,
        "num_points": args.num_points,
        "max_vel": args.max_vel,
        "max_acc": args.max_acc,
        "waypoint_thresh": args.waypoint_thresh,
        "timeout": args.timeout,
        "waypoints": waypoints,
        "completed": completed,
        "skipped": skipped,
        "total": len(waypoints),
        "elapsed_seconds": round(elapsed, 2),
        "success": skipped == 0,
    }
    meta_path = os.path.join(results_dir, "meta.json")
    with open(meta_path, "w") as f:
        json.dump(meta, f, indent=2)
    rospy.loginfo("Wrote %s", meta_path)

    return skipped == 0

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main():
    parser = argparse.ArgumentParser(description="Fly a trajectory and record data")
    parser.add_argument("shape", choices=GENERATORS.keys())
    parser.add_argument("--radius", type=float, default=5.0)
    parser.add_argument("--size", type=float, default=10.0)
    parser.add_argument("--center-x", type=float, default=0.0)
    parser.add_argument("--center-y", type=float, default=0.0)
    parser.add_argument("--num-points", type=int, default=16)
    parser.add_argument("--max-vel", type=float, default=2.0)
    parser.add_argument("--max-acc", type=float, default=6.0)
    parser.add_argument("--waypoint-thresh", type=float, default=1.5)
    parser.add_argument("--timeout", type=int, default=120)
    parser.add_argument("--results-dir", required=True)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    waypoints = GENERATORS[args.shape](args)

    if args.dry_run:
        print("Shape: %s" % args.shape)
        print("Waypoints (%d):" % len(waypoints))
        for i, (x, y) in enumerate(waypoints):
            print("  %2d: (%.3f, %.3f)" % (i, x, y))
        return

    os.makedirs(args.results_dir, exist_ok=True)

    rospy.init_node("fly_trajectory", anonymous=True)

    capture_obstacles(args.results_dir)

    success = fly(args, waypoints, args.results_dir)
    sys.exit(0 if success else 1)


if __name__ == "__main__":
    main()
