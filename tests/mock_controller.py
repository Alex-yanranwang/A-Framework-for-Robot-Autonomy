#!/usr/bin/env python3
"""Exercise the actual controller against synthetic feedback on a private ROS master."""
from pathlib import Path
import time
from smoke_sim import run_isolated


def check():
    import rospy
    from mavros_msgs.msg import AttitudeTarget, RCIn, State
    from mavros_msgs.srv import CommandBool, CommandBoolResponse, SetMode, SetModeResponse
    from nav_msgs.msg import Odometry
    from quadrotor_msgs.msg import TakeoffLand
    from sensor_msgs.msg import Imu

    rospy.init_node("mock_fcu", anonymous=True)
    state = State(connected=True, armed=False, mode="MANUAL")
    rc = RCIn(channels=[1500, 1500, 1500, 1500, 2000, 2000, 1500, 1000])
    odom = Odometry()
    odom.pose.pose.orientation.w = 1
    imu = Imu()
    imu.orientation.w = 1
    imu.linear_acceleration.z = 9.81
    calls = []
    outputs = []
    accept_mode = confirm_mode = accept_arm = confirm_arm = False

    def set_mode(req):
        calls.append(req.custom_mode)
        if confirm_mode:
            state.mode = req.custom_mode
        return SetModeResponse(mode_sent=accept_mode)

    def arm(req):
        calls.append("arm" if req.value else "disarm")
        if confirm_arm:
            state.armed = req.value
        return CommandBoolResponse(success=accept_arm)

    rospy.Service("/mock/mode", SetMode, set_mode)
    rospy.Service("/mock/arm", CommandBool, arm)
    rospy.Subscriber("/mock/attitude", AttitudeTarget, lambda msg: outputs.append(msg.thrust))
    streams = {"state": state, "rc": rc, "imu": imu, "controller/odom": odom}
    pubs = {key: rospy.Publisher("/mock/" + key, type(msg), queue_size=1)
            for key, msg in streams.items()}
    trigger = rospy.Publisher("/mock/controller/takeoff_land", TakeoffLand, queue_size=1)

    def send(seconds, omit=None):
        until = time.monotonic() + seconds
        while time.monotonic() < until:
            for key, msg in streams.items():
                if key != omit:
                    msg.header.stamp = rospy.Time.now()
                    pubs[key].publish(msg)
            time.sleep(0.02)

    def request(omit=None):
        trigger.publish(TakeoffLand(takeoff_land_cmd=TakeoffLand.TAKEOFF))
        send(0.35, omit)

    def expect(expected):
        if calls != expected:
            raise RuntimeError(f"Expected {expected}, got {calls}")
        calls.clear()

    for _ in range(50):
        send(0.2)
        if outputs and trigger.get_num_connections():
            break
    else:
        raise RuntimeError("Controller did not initialise")

    rc.channels[2] = 1750
    send(0.1)
    request()
    rc.channels[2] = 1500
    send(0.1)
    send(0.65, omit="rc")
    request(omit="rc")
    expect([])
    send(0.15)
    request()
    expect(["OFFBOARD"])  # mode service refused the request
    accept_mode = True
    request()
    send(3.1)
    expect(["OFFBOARD", "MANUAL"])  # sent but never confirmed
    confirm_mode = True
    request()
    expect(["OFFBOARD", "arm", "MANUAL"])  # arming denied
    accept_arm = True
    request()
    send(3.1)
    expect(["OFFBOARD", "arm", "MANUAL"])  # service accepted, state never armed
    confirm_arm = True
    for missing in ("controller/odom", "imu", "rc"):
        state.armed = False
        send(0.25)
        request()
        expect(["OFFBOARD", "arm"])
        send(0.85, omit=missing)
        expect(["MANUAL"])  # no disarm request on loss of feedback
    print("Mock FCU checks passed for RC, mode, arming and input loss.")


if __name__ == "__main__":
    run_isolated([str(Path(__file__).resolve().with_suffix(".launch"))], check)
