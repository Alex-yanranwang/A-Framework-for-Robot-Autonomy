#!/usr/bin/env python3
"""Plot trajectory results: top-down map, tracking error, velocity, acceleration."""

import argparse
import csv
import json
import math
import os
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np


def load_csv(path):
    with open(path) as f:
        reader = csv.DictReader(f)
        rows = [row for row in reader]
    return rows


def point_to_segment_dist(px, py, ax, ay, bx, by):
    """Distance from point (px,py) to segment (ax,ay)-(bx,by)."""
    dx, dy = bx - ax, by - ay
    len_sq = dx * dx + dy * dy
    if len_sq == 0:
        return math.sqrt((px - ax) ** 2 + (py - ay) ** 2)
    t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / len_sq))
    proj_x = ax + t * dx
    proj_y = ay + t * dy
    return math.sqrt((px - proj_x) ** 2 + (py - proj_y) ** 2)


def main():
    parser = argparse.ArgumentParser(description="Plot trajectory results")
    parser.add_argument("results_dir", help="Directory containing odom.csv, meta.json, obstacles.csv")
    parser.add_argument("--output", help="Output image path (default: <results_dir>/<shape>.png)")
    args = parser.parse_args()

    results_dir = args.results_dir

    # Load meta
    meta_path = os.path.join(results_dir, "meta.json")
    if not os.path.exists(meta_path):
        print("Error: %s not found" % meta_path)
        sys.exit(1)
    with open(meta_path) as f:
        meta = json.load(f)

    # Load odom
    odom_path = os.path.join(results_dir, "odom.csv")
    if not os.path.exists(odom_path):
        print("Error: %s not found" % odom_path)
        sys.exit(1)
    odom_rows = load_csv(odom_path)
    if not odom_rows:
        print("Error: odom.csv is empty")
        sys.exit(1)

    t = np.array([float(r["timestamp"]) for r in odom_rows])
    x = np.array([float(r["x"]) for r in odom_rows])
    y = np.array([float(r["y"]) for r in odom_rows])
    vx = np.array([float(r["vx"]) for r in odom_rows])
    vy = np.array([float(r["vy"]) for r in odom_rows])

    waypoints = meta["waypoints"]
    wp_x = [w[0] for w in waypoints]
    wp_y = [w[1] for w in waypoints]

    # Load obstacles (optional)
    obs_x, obs_y = [], []
    obs_path = os.path.join(results_dir, "obstacles.csv")
    if os.path.exists(obs_path):
        obs_rows = load_csv(obs_path)
        obs_x = [float(r["x"]) for r in obs_rows]
        obs_y = [float(r["y"]) for r in obs_rows]

    # Compute velocity magnitude
    speed = np.sqrt(vx ** 2 + vy ** 2)

    # Compute acceleration via finite difference
    dt = np.diff(t)
    dt[dt == 0] = 1e-6
    acc_x = np.diff(vx) / dt
    acc_y = np.diff(vy) / dt
    acc_mag = np.sqrt(acc_x ** 2 + acc_y ** 2)
    t_acc = t[:-1] + dt / 2

    # Compute tracking error (distance to nearest planned path segment)
    # Build segments from waypoints (closed if circle/figure8/square)
    segments = []
    for i in range(len(waypoints) - 1):
        segments.append((waypoints[i][0], waypoints[i][1],
                         waypoints[i + 1][0], waypoints[i + 1][1]))
    if meta["shape"] in ("circle", "figure8", "square"):
        segments.append((waypoints[-1][0], waypoints[-1][1],
                         waypoints[0][0], waypoints[0][1]))

    track_err = np.zeros(len(x))
    for i in range(len(x)):
        min_d = float("inf")
        for ax, ay, bx, by in segments:
            d = point_to_segment_dist(x[i], y[i], ax, ay, bx, by)
            if d < min_d:
                min_d = d
        track_err[i] = min_d

    rmse = float(np.sqrt(np.mean(track_err ** 2)))
    max_err = float(np.max(track_err))

    # --- Plot ---
    fig = plt.figure(figsize=(14, 10))
    fig.suptitle("%s trajectory — %d/%d waypoints" % (
        meta["shape"], meta["completed"], meta["total"]), fontsize=14)

    # 1) Top-down map (large, spans left column)
    ax1 = fig.add_subplot(2, 2, (1, 3))
    if obs_x:
        ax1.scatter(obs_x, obs_y, s=1, c="gray", alpha=0.3, label="obstacles")
    # Planned path
    closed_x = wp_x + ([wp_x[0]] if meta["shape"] in ("circle", "figure8", "square") else [])
    closed_y = wp_y + ([wp_y[0]] if meta["shape"] in ("circle", "figure8", "square") else [])
    ax1.plot(closed_x, closed_y, "b--", linewidth=1, label="planned path")
    for i, (wx, wy) in enumerate(waypoints):
        ax1.annotate(str(i), (wx, wy), fontsize=6, ha="center", va="bottom",
                     color="blue")
    ax1.plot(wp_x, wp_y, "b.", markersize=4)
    # Actual path
    ax1.plot(x, y, "orange", linewidth=1.2, label="actual path")
    ax1.plot(x[0], y[0], "go", markersize=8, label="start")
    ax1.plot(x[-1], y[-1], "rs", markersize=8, label="end")
    ax1.set_xlabel("X (m)")
    ax1.set_ylabel("Y (m)")
    ax1.set_aspect("equal")
    ax1.legend(loc="upper right", fontsize=7)
    ax1.set_title("Top-down view")
    ax1.grid(True, alpha=0.3)

    # 2) Tracking error
    ax2 = fig.add_subplot(2, 2, 2)
    ax2.plot(t, track_err, "purple", linewidth=0.8)
    ax2.axhline(rmse, color="blue", linestyle="--", linewidth=0.8,
                label="RMSE=%.2f m" % rmse)
    ax2.axhline(max_err, color="red", linestyle="--", linewidth=0.8,
                label="max=%.2f m" % max_err)
    ax2.set_xlabel("Time (s)")
    ax2.set_ylabel("Error (m)")
    ax2.set_title("Tracking error")
    ax2.legend(fontsize=7)
    ax2.grid(True, alpha=0.3)

    # 3) Velocity
    ax3 = fig.add_subplot(2, 2, 4)
    ax3.plot(t, speed, "green", linewidth=0.8, label="speed")
    ax3.axhline(meta["max_vel"], color="red", linestyle="--", linewidth=0.8,
                label="max_vel=%.1f" % meta["max_vel"])
    ax3.set_xlabel("Time (s)")
    ax3.set_ylabel("Speed (m/s)")
    ax3.set_title("Velocity")
    ax3.legend(fontsize=7)
    ax3.grid(True, alpha=0.3)

    plt.tight_layout()

    # Output
    if args.output:
        out_path = args.output
    else:
        out_path = os.path.join(results_dir, "%s.png" % meta["shape"])
    fig.savefig(out_path, dpi=150)
    print("Plot saved to %s" % out_path)

    # Print summary
    print("")
    print("=== Trajectory Summary ===")
    print("Shape:      %s" % meta["shape"])
    print("Waypoints:  %d/%d completed, %d skipped" % (
        meta["completed"], meta["total"], meta["skipped"]))
    print("Duration:   %.1f s" % meta["elapsed_seconds"])
    print("RMSE:       %.3f m" % rmse)
    print("Max error:  %.3f m" % max_err)
    print("Max speed:  %.2f m/s" % float(np.max(speed)))
    if len(acc_mag) > 0:
        print("Max accel:  %.2f m/s²" % float(np.max(acc_mag)))


if __name__ == "__main__":
    main()
