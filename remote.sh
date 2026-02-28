#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONF="$SCRIPT_DIR/remote.conf"

if [ ! -f "$CONF" ]; then
    echo "Error: remote.conf not found."
    echo "Run: cp remote.conf.example remote.conf"
    exit 1
fi

source "$CONF"
REMOTE="$REMOTE_USER@$REMOTE_HOST"
CONTAINER="${CONTAINER_NAME:-a-framework}"

# --- State detection helpers ---

image_exists() {
  ssh "$REMOTE" "docker image inspect $IMAGE_NAME" >/dev/null 2>&1
}

container_running() {
  ssh "$REMOTE" "docker inspect -f '{{.State.Running}}' $CONTAINER 2>/dev/null" | grep -q true
}

workspace_built() {
  ssh "$REMOTE" "docker exec $CONTAINER test -f /catkin_ws/devel/setup.bash" 2>/dev/null
}

sim_running() {
  ssh "$REMOTE" "docker exec $CONTAINER pgrep -f rosmaster" >/dev/null 2>&1
}

case "$1" in
  build)
    if image_exists; then
      echo "Image already built. Use '$0 rebuild' to force."
    else
      echo "Building Docker image on $REMOTE_HOST..."
      ssh "$REMOTE" "cd ~/$REMOTE_DIR && docker build -t $IMAGE_NAME ."
    fi
    ;;

  up)
    if container_running; then
      echo "Container already running."
    else
      echo "Starting container in background on $REMOTE_HOST..."
      ssh "$REMOTE" "cd ~/$REMOTE_DIR && docker rm -f $CONTAINER 2>/dev/null; docker run -d --name $CONTAINER --network=host -v \$(pwd)/src:/catkin_ws/src -v \$(pwd)/scripts:/scripts:ro $IMAGE_NAME tail -f /dev/null"
      echo "Container running. Use: $0 exec <cmd>"
    fi
    ;;

  down)
    echo "Stopping container on $REMOTE_HOST..."
    ssh "$REMOTE" "docker rm -f $CONTAINER"
    ;;

  exec)
    shift
    if [ -z "$1" ]; then
      echo "Usage: $0 exec <command>"
      echo "Example: $0 exec catkin_make"
      exit 1
    fi
    if [ -t 0 ]; then
      ssh -t "$REMOTE" "docker exec -it $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && [ -f /catkin_ws/devel/setup.bash ] && source /catkin_ws/devel/setup.bash && $*'"
    else
      ssh "$REMOTE" "docker exec $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && [ -f /catkin_ws/devel/setup.bash ] && source /catkin_ws/devel/setup.bash && $*'"
    fi
    ;;

  ssh)
    shift
    if [ -z "$1" ]; then
      echo "Usage: $0 ssh <command>"
      echo "Example: $0 ssh git pull"
      exit 1
    fi
    ssh "$REMOTE" "cd ~/$REMOTE_DIR && $*"
    ;;

  sync)
    echo "Syncing src/ to $REMOTE_HOST..."
    rsync -avz --delete --exclude='build/' --exclude='devel/' --exclude='CATKIN_IGNORE' \
      "$SCRIPT_DIR/src/" "$REMOTE:~/$REMOTE_DIR/src/"
    echo "Done."
    ;;

  sim)
    if sim_running; then
      echo "Simulation already running."
    else
      echo "Starting simulation (detached)..."
      ssh "$REMOTE" "docker exec $CONTAINER bash -c 'pkill -f roslaunch; pkill -f rosmaster' 2>/dev/null" || true
      sleep 1
      ssh "$REMOTE" "docker exec -d $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && source /catkin_ws/devel/setup.bash && roslaunch ego_planner single_run_in_sim.launch rviz:=false'"
      sleep 3
      echo "Simulation started in background."
    fi
    ;;

  goal)
    x="${2:-10}"
    y="${3:-5}"
    z="${4:-1}"
    echo "Sending goal: x=$x y=$y z=$z"
    ssh "$REMOTE" "docker exec $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && source /catkin_ws/devel/setup.bash && rostopic pub /move_base_simple/goal geometry_msgs/PoseStamped \"{header: {frame_id: world}, pose: {position: {x: $x, y: $y, z: $z}, orientation: {w: 1}}}\" --once'"
    ;;

  foxglove)
    echo "Starting rosbridge websocket + SSH tunnel..."
    ssh "$REMOTE" "docker exec -d $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && [ -f /catkin_ws/devel/setup.bash ] && source /catkin_ws/devel/setup.bash && roslaunch rosbridge_server rosbridge_websocket.launch'" 2>/dev/null
    sleep 2
    echo "Tunnelling port 9090 to localhost..."
    echo "Open Foxglove Studio and connect to: ws://localhost:9090"
    echo "Press Ctrl+C to stop the tunnel"
    ssh -N -L 9090:localhost:9090 "$REMOTE"
    ;;

  vnc)
    echo "Starting VNC + RViz on server..."
    ssh "$REMOTE" "docker exec $CONTAINER bash /catkin_ws/src/scripts/start_vnc.sh" 2>/dev/null || \
    ssh "$REMOTE" "docker exec $CONTAINER bash /scripts/start_vnc.sh" 2>/dev/null
    # Launch RViz inside VNC if sim is running
    ssh "$REMOTE" "docker exec -d -e DISPLAY=:99 $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && source /catkin_ws/devel/setup.bash && rviz -d /catkin_ws/src/planner/plan_manage/launch/sim.rviz'" 2>/dev/null
    sleep 1
    echo "Tunnelling VNC to localhost:6080..."
    echo "Open http://localhost:6080/vnc.html in your browser"
    echo "Press Ctrl+C to stop"
    ssh -N -L 6080:localhost:6080 "$REMOTE"
    ;;

  run)
    set +e

    # Step 1: Build image if needed
    if image_exists; then
      echo "Image already built."
    else
      echo "Building Docker image..."
      ssh "$REMOTE" "cd ~/$REMOTE_DIR && docker build -t $IMAGE_NAME ."
    fi

    # Step 2: Start container if needed
    if container_running; then
      echo "Container already running."
    else
      echo "Starting container..."
      ssh "$REMOTE" "cd ~/$REMOTE_DIR && docker rm -f $CONTAINER 2>/dev/null; docker run -d --name $CONTAINER --network=host -v \$(pwd)/src:/catkin_ws/src -v \$(pwd)/scripts:/scripts:ro $IMAGE_NAME tail -f /dev/null"
    fi

    # Step 3: Compile if needed
    if workspace_built; then
      echo "Workspace already compiled."
    else
      echo "Compiling workspace..."
      ssh "$REMOTE" "docker exec $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && catkin_make --pkg quadrotor_msgs -DCMAKE_BUILD_TYPE=Release -C /catkin_ws'"
      ssh "$REMOTE" "docker exec $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && catkin_make -DCMAKE_BUILD_TYPE=Release -C /catkin_ws'"
    fi

    # Step 4: Start sim in background if not running
    if sim_running; then
      echo "Simulation already running."
    else
      echo "Starting simulation..."
      ssh "$REMOTE" "docker exec -d $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && source /catkin_ws/devel/setup.bash && roslaunch ego_planner single_run_in_sim.launch rviz:=false'"
      echo "Waiting for rosmaster..."
      for i in $(seq 1 15); do
        if sim_running; then
          break
        fi
        sleep 1
      done
      if ! sim_running; then
        echo "Error: simulation failed to start."
        exit 1
      fi
      echo "Simulation started."
    fi

    # Step 5: Start rosbridge + tunnel (same as foxglove command)
    ssh "$REMOTE" "docker exec $CONTAINER bash -c 'pkill -9 -f rosbridge'" 2>/dev/null || true
    sleep 1
    echo "Starting rosbridge websocket..."
    ssh "$REMOTE" "docker exec -d $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && [ -f /catkin_ws/devel/setup.bash ] && source /catkin_ws/devel/setup.bash && roslaunch rosbridge_server rosbridge_websocket.launch'" 2>/dev/null
    sleep 2
    echo ""
    echo "Connect Foxglove to ws://localhost:9090"
    echo "Send goals:  ./remote.sh goal 10 5 1"
    echo "Press Ctrl+C to stop the tunnel"
    ssh -N -L 9090:localhost:9090 "$REMOTE"
    ;;

  status)
    echo "Image:     $(image_exists && echo 'built' || echo 'not built')"
    echo "Container: $(container_running && echo 'running' || echo 'stopped')"
    echo "Workspace: $(workspace_built && echo 'compiled' || echo 'not compiled')"
    echo "Sim:       $(sim_running && echo 'running' || echo 'stopped')"
    ;;

  rebuild)
    echo "Force rebuilding Docker image on $REMOTE_HOST..."
    ssh "$REMOTE" "cd ~/$REMOTE_DIR && docker build --no-cache -t $IMAGE_NAME ."
    ;;

  recompile)
    echo "Recompiling workspace..."
    ssh "$REMOTE" "docker exec $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && catkin_make --pkg quadrotor_msgs -DCMAKE_BUILD_TYPE=Release -C /catkin_ws'"
    ssh "$REMOTE" "docker exec $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && catkin_make -DCMAKE_BUILD_TYPE=Release -C /catkin_ws'"
    echo "Done."
    ;;

  shell)
    echo "Opening SSH shell on $REMOTE_HOST..."
    ssh "$REMOTE"
    ;;

  *)
    echo "Usage: $0 {run|status|build|rebuild|up|down|sync|sim|recompile|exec|goal|foxglove|vnc|ssh|shell}"
    echo ""
    echo "Quick start:"
    echo "  run            - Do everything: build, up, compile, sim, foxglove tunnel"
    echo "  status         - Show what's currently running"
    echo ""
    echo "Commands:"
    echo "  build          - Build the Docker image (skips if already built)"
    echo "  rebuild        - Force rebuild the Docker image (--no-cache)"
    echo "  up             - Start the container (skips if already running)"
    echo "  down           - Stop and remove the container"
    echo "  sync           - Rsync src/ to the server (no git needed)"
    echo "  sim            - Start simulation in background (skips if running)"
    echo "  recompile      - Force recompile the catkin workspace"
    echo "  exec <cmd>     - Run a command inside the running container"
    echo "  goal [x y z]   - Send a goal point to the drone (default: 10 5 1)"
    echo "  foxglove       - Start rosbridge + SSH tunnel for Foxglove Studio"
    echo "  vnc            - Start RViz via VNC (open localhost:6080/vnc.html)"
    echo "  ssh <cmd>      - Run a command on the server (in the repo dir)"
    echo "  shell          - SSH into the remote server"
    echo ""
    echo "Examples:"
    echo "  $0 run                  # first time: does everything"
    echo "  $0 run                  # again: skips build/up/compile, starts sim + tunnel"
    echo "  $0 goal 15 -5 2         # send drone to waypoint (in another terminal)"
    echo "  $0 sync && $0 recompile # after code changes"
    echo "  $0 status               # check what's running"
    echo "  $0 down                 # tear down"
    exit 1
    ;;
esac
