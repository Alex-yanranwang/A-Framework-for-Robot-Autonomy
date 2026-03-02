#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CONF="$SCRIPT_DIR/remote.conf"

# --- Setup (runs before config is needed) ---

if [ "$1" = "setup" ]; then
  echo "=== run.sh setup ==="
  echo ""

  if [ -f "$CONF" ]; then
    printf "remote.conf already exists. Overwrite? [y/N] "
    read -r answer
    if [ "$answer" != "y" ] && [ "$answer" != "Y" ]; then
      echo "Aborted."
      exit 0
    fi
  fi

  # Local vs remote
  echo "Run locally or on a remote server?"
  echo "  1) Local  (Docker on this machine)"
  echo "  2) Remote (Docker on a server, accessed via SSH)"
  printf "Choice [1/2]: "
  read -r mode_choice

  if [ "$mode_choice" = "1" ]; then
    LOCAL_MODE=true
  else
    LOCAL_MODE=false
    printf "Remote username: "
    read -r REMOTE_USER
    printf "Remote host (IP or hostname): "
    read -r REMOTE_HOST
    DEFAULT_DIR="$(basename "$SCRIPT_DIR")"
    printf "Repo directory on remote [%s]: " "$DEFAULT_DIR"
    read -r REMOTE_DIR
    REMOTE_DIR="${REMOTE_DIR:-$DEFAULT_DIR}"
  fi

  printf "Docker image name [a-framework]: "
  read -r IMAGE_NAME
  IMAGE_NAME="${IMAGE_NAME:-a-framework}"

  # Write config
  cat > "$CONF" <<CONF_EOF
## Configuration for ./run.sh

CONF_EOF

  if [ "$LOCAL_MODE" = "true" ]; then
    cat >> "$CONF" <<CONF_EOF
LOCAL_MODE=true

## Remote server settings (not used in local mode)
REMOTE_USER=
REMOTE_HOST=
REMOTE_DIR=
CONF_EOF
  else
    cat >> "$CONF" <<CONF_EOF
# LOCAL_MODE=true

## Remote server settings
REMOTE_USER=$REMOTE_USER
REMOTE_HOST=$REMOTE_HOST
REMOTE_DIR=$REMOTE_DIR
CONF_EOF
  fi

  cat >> "$CONF" <<CONF_EOF

## Docker settings
IMAGE_NAME=$IMAGE_NAME
CONF_EOF

  echo ""
  echo "Wrote $CONF"

  # Test SSH connection for remote mode
  if [ "$LOCAL_MODE" != "true" ]; then
    echo ""
    printf "Test SSH connection to %s@%s? [Y/n] " "$REMOTE_USER" "$REMOTE_HOST"
    read -r test_ssh
    if [ "$test_ssh" != "n" ] && [ "$test_ssh" != "N" ]; then
      if ssh -o ConnectTimeout=5 "$REMOTE_USER@$REMOTE_HOST" "echo 'SSH connection successful.'"; then
        echo "Connection OK."
      else
        echo "Warning: SSH connection failed. Check your settings in remote.conf."
      fi
    fi
  fi

  # Offer completions
  echo ""
  ZSHRC="${ZDOTDIR:-$HOME}/.zshrc"
  COMPLETION_LINE='eval "$(./run.sh --completions)"'
  if [ -f "$ZSHRC" ] && grep -qF "$COMPLETION_LINE" "$ZSHRC" 2>/dev/null; then
    echo "Tab completions already in $ZSHRC."
  else
    printf "Add tab completions to %s? [Y/n] " "$ZSHRC"
    read -r add_comp
    if [ "$add_comp" != "n" ] && [ "$add_comp" != "N" ]; then
      echo "" >> "$ZSHRC"
      echo "# run.sh tab completions" >> "$ZSHRC"
      echo "eval \"\$($(cd "$SCRIPT_DIR" && pwd)/run.sh --completions)\"" >> "$ZSHRC"
      echo "Added. Run 'source $ZSHRC' or open a new terminal to activate."
    fi
  fi

  echo ""
  echo "Setup complete. Run: $0 run"
  exit 0
fi

if [ ! -f "$CONF" ]; then
    echo "Error: remote.conf not found."
    echo "Run: $0 setup"
    exit 1
fi

source "$CONF"
CONTAINER="${CONTAINER_NAME:-a-framework}"

# --- Local vs remote execution ---

if [ "$LOCAL_MODE" = "true" ]; then
  REPO_DIR="$SCRIPT_DIR"
  run_cmd()     { bash -c "$1"; }
  run_cmd_tty() { bash -c "$1"; }
else
  REMOTE="$REMOTE_USER@$REMOTE_HOST"
  REPO_DIR="~/$REMOTE_DIR"
  run_cmd()     { ssh "$REMOTE" "$1"; }
  run_cmd_tty() { ssh -t "$REMOTE" "$1"; }
fi

# --- State detection helpers ---

image_exists() {
  run_cmd "docker image inspect $IMAGE_NAME" >/dev/null 2>&1
}

container_running() {
  run_cmd "docker inspect -f '{{.State.Running}}' $CONTAINER 2>/dev/null" | grep -q true
}

workspace_built() {
  run_cmd "docker exec $CONTAINER test -f /catkin_ws/devel/setup.bash" 2>/dev/null
}

sim_running() {
  run_cmd "docker exec $CONTAINER pgrep -f rosmaster" >/dev/null 2>&1
}

require_container() {
  if ! container_running; then
    echo "Error: container is not running."
    echo "Start it with: $0 up  (or: $0 run)"
    exit 1
  fi
}

# --- Tunnel helper (no-op in local mode) ---

start_tunnel() {
  local port="$1"
  if [ "$LOCAL_MODE" = "true" ]; then
    echo "Running locally — no tunnel needed (port $port is already on localhost)."
    echo "Press Ctrl+C to stop"
    # Keep the script alive so Ctrl+C workflow is the same
    tail -f /dev/null
  else
    # Suppress "channel: open failed" noise when the remote port is temporarily
    # unavailable (e.g. rosbridge restarting). The tunnel stays alive and
    # reconnects automatically once the port is listening again.
    ssh -N -L "$port:localhost:$port" "$REMOTE" 2>/dev/null
  fi
}

# --- Completions (source this or add to .zshrc) ---
# Usage: eval "$(./run.sh --completions)"
if [ "$1" = "--completions" ]; then
  cat <<'COMP'
_run_sh() {
  local commands=(setup run status restart build rebuild-image up down sync sim recompile exec goal foxglove topics sub hz nodes logs stop ssh shell traj)
  if (( CURRENT == 2 )); then
    _describe 'command' commands
  elif (( CURRENT == 3 )); then
    case "${words[2]}" in
      run)
        local flags=('--no-foxglove:Skip rosbridge and Foxglove tunnel')
        _describe 'flag' flags
        ;;
      down)
        local flags=('--force:Skip safety warning if sim is running')
        _describe 'flag' flags
        ;;
      traj)
        local shapes=('figure8:Figure-8 trajectory' 'circle:Circular trajectory' 'square:Square trajectory' 'line:Straight line trajectory')
        _describe 'shape' shapes
        ;;
      sub|hz)
        local topics
        topics=("${(@f)$(./run.sh topics 2>/dev/null)}")
        if (( ${#topics} > 0 )); then
          _describe 'topic' topics
        fi
        ;;
    esac
  elif (( CURRENT >= 4 )) && [[ "${words[2]}" == "traj" ]]; then
    local flags=('--radius:Radius for circle/figure8' '--size:Side length for square/line' '--center-x:Center X' '--center-y:Center Y' '--num-points:Number of waypoints' '--max-vel:Max velocity' '--max-acc:Max acceleration' '--waypoint-thresh:Proximity to advance' '--timeout:Max seconds' '--no-plot:Skip plotting' '--dry-run:Print waypoints only')
    _describe 'flag' flags
  fi
}
compdef _run_sh run.sh
compdef _run_sh ./run.sh
COMP
  exit 0
fi

case "$1" in
  build)
    if image_exists; then
      echo "Image already built. Use '$0 rebuild-image' to force."
    else
      echo "Building Docker image..."
      run_cmd "cd $REPO_DIR && docker build -t $IMAGE_NAME ."
    fi
    ;;

  up)
    if container_running; then
      echo "Container already running."
    else
      echo "Starting container in background..."
      run_cmd "cd $REPO_DIR && docker rm -f $CONTAINER 2>/dev/null; docker run -d --name $CONTAINER --network=host -v \$(pwd)/src:/catkin_ws/src -v \$(pwd)/scripts:/scripts:ro $IMAGE_NAME tail -f /dev/null"
      echo "Container running. Use: $0 exec <cmd>"
    fi
    ;;

  down)
    FORCE=false
    for arg in "${@:2}"; do
      case "$arg" in
        --force) FORCE=true ;;
      esac
    done
    if [ "$FORCE" = "false" ] && sim_running; then
      echo "Warning: simulation is currently running."
      echo "Stopping container in 3 seconds... (Ctrl+C to cancel, or use --force to skip)"
      sleep 3
    fi
    echo "Stopping container..."
    run_cmd "docker rm -f $CONTAINER"
    ;;

  exec)
    require_container
    shift
    if [ -z "$1" ]; then
      echo "Usage: $0 exec <command>"
      echo "Example: $0 exec catkin_make"
      exit 1
    fi
    ESCAPED_ARGS="$(printf '%q ' "$@")"
    CMD="source /opt/ros/noetic/setup.bash && [ -f /catkin_ws/devel/setup.bash ] && source /catkin_ws/devel/setup.bash && $ESCAPED_ARGS"
    if [ -t 0 ]; then
      run_cmd_tty "docker exec -it $CONTAINER bash -c $(printf '%q' "$CMD")"
    else
      run_cmd "docker exec $CONTAINER bash -c $(printf '%q' "$CMD")"
    fi
    ;;

  ssh)
    if [ "$LOCAL_MODE" = "true" ]; then
      echo "Running locally — use '$0 exec' to run commands in the container."
      exit 0
    fi
    shift
    if [ -z "$1" ]; then
      echo "Usage: $0 ssh <command>"
      echo "Example: $0 ssh git pull"
      exit 1
    fi
    ssh "$REMOTE" "cd ~/$REMOTE_DIR && $*"
    ;;

  sync)
    if [ "$LOCAL_MODE" = "true" ]; then
      echo "Running locally — src/ is already mounted. Nothing to sync."
      exit 0
    fi
    echo "Syncing src/ to $REMOTE_HOST..."
    rsync -avz --delete --exclude='build/' --exclude='devel/' --exclude='CATKIN_IGNORE' \
      "$SCRIPT_DIR/src/" "$REMOTE:~/$REMOTE_DIR/src/"
    echo "Done."
    echo "Note: only src/ is synced. To sync other files, use rsync manually."
    ;;

  sim)
    require_container
    if sim_running; then
      echo "Simulation already running."
    else
      shift
      LAUNCH_FILE="${1:-single_run_in_sim.launch}"
      LAUNCH_ARGS="${*:2}"
      if [ -z "$LAUNCH_ARGS" ] && [ "$LAUNCH_FILE" = "single_run_in_sim.launch" ]; then
        LAUNCH_ARGS="rviz:=false"
      fi
      echo "Starting simulation (detached)..."
      run_cmd "docker exec $CONTAINER bash -c 'pkill -f roslaunch; pkill -f rosmaster; pkill -f rosbridge' 2>/dev/null" || true
      sleep 1
      run_cmd "docker exec -d $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && source /catkin_ws/devel/setup.bash && roslaunch ego_planner $LAUNCH_FILE $LAUNCH_ARGS'"
      sleep 3
      echo "Simulation started in background."
    fi
    ;;

  goal)
    require_container
    x="${2:-10}"
    y="${3:-5}"
    z="${4:-1}"
    echo "Sending goal: x=$x y=$y z=$z"
    run_cmd "docker exec $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && source /catkin_ws/devel/setup.bash && rostopic pub /move_base_simple/goal geometry_msgs/PoseStamped \"{header: {frame_id: world}, pose: {position: {x: $x, y: $y, z: $z}, orientation: {w: 1}}}\" --once'"
    ;;

  foxglove)
    require_container
    echo "Starting rosbridge websocket..."
    run_cmd "docker exec -d $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && [ -f /catkin_ws/devel/setup.bash ] && source /catkin_ws/devel/setup.bash && roslaunch rosbridge_server rosbridge_websocket.launch'" 2>/dev/null
    sleep 2
    echo "Open Foxglove Studio and connect to: ws://localhost:9090"
    echo "Press Ctrl+C to stop"
    start_tunnel 9090
    ;;

  run)
    NO_FOXGLOVE=false
    for arg in "${@:2}"; do
      case "$arg" in
        --no-foxglove) NO_FOXGLOVE=true ;;
      esac
    done

    # Step 1: Build image if needed
    if image_exists; then
      echo "Image already built."
    else
      echo "Building Docker image..."
      run_cmd "cd $REPO_DIR && docker build -t $IMAGE_NAME ." || { echo "Error: image build failed."; exit 1; }
    fi

    # Step 2: Start container if needed
    if container_running; then
      echo "Container already running."
    else
      echo "Starting container..."
      run_cmd "cd $REPO_DIR && docker rm -f $CONTAINER 2>/dev/null; docker run -d --name $CONTAINER --network=host -v \$(pwd)/src:/catkin_ws/src -v \$(pwd)/scripts:/scripts:ro $IMAGE_NAME tail -f /dev/null" || { echo "Error: failed to start container."; exit 1; }
    fi

    # Step 3: Compile if needed
    if workspace_built; then
      echo "Workspace already compiled."
    else
      echo "Compiling workspace..."
      # TODO: -C /catkin_ws is redundant (container WORKDIR is /catkin_ws) — consider removing
      run_cmd "docker exec $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && catkin_make --pkg quadrotor_msgs -DCMAKE_BUILD_TYPE=Release -C /catkin_ws'" || { echo "Error: compilation failed (quadrotor_msgs)."; exit 1; }
      run_cmd "docker exec $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && catkin_make -DCMAKE_BUILD_TYPE=Release -C /catkin_ws'" || { echo "Error: compilation failed."; exit 1; }
    fi

    # Step 4: Start sim in background if not running
    if sim_running; then
      echo "Simulation already running."
    else
      echo "Starting simulation..."
      run_cmd "docker exec -d $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && source /catkin_ws/devel/setup.bash && roslaunch ego_planner single_run_in_sim.launch rviz:=false'" || { echo "Error: failed to start simulation."; exit 1; }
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

    # Step 5: Start rosbridge + tunnel (unless --no-foxglove)
    if [ "$NO_FOXGLOVE" = "true" ]; then
      echo ""
      echo "Simulation running. Send goals: ./run.sh goal 10 5 1"
    else
      run_cmd "docker exec $CONTAINER bash -c 'pkill -9 -f rosbridge'" 2>/dev/null || true
      sleep 1
      echo "Starting rosbridge websocket..."
      run_cmd "docker exec -d $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && [ -f /catkin_ws/devel/setup.bash ] && source /catkin_ws/devel/setup.bash && roslaunch rosbridge_server rosbridge_websocket.launch'" 2>/dev/null
      sleep 2
      echo ""
      echo "Connect Foxglove to ws://localhost:9090"
      echo "Send goals:  ./run.sh goal 10 5 1"
      echo "Press Ctrl+C to stop"
      start_tunnel 9090
    fi
    ;;

  traj)
    require_container
    shift
    SHAPE="$1"
    if [ -z "$SHAPE" ]; then
      echo "Usage: $0 traj <shape> [flags]"
      echo ""
      echo "Shapes: figure8, circle, square, line"
      echo ""
      echo "Trajectory params:"
      echo "  --radius <float>         Radius for circle/figure8 (default: 5.0)"
      echo "  --size <float>           Side length for square/line (default: 10.0)"
      echo "  --center-x <float>       Center X (default: 0.0)"
      echo "  --center-y <float>       Center Y (default: 0.0)"
      echo "  --num-points <int>       Number of waypoints (default: 16)"
      echo ""
      echo "Planner params (triggers sim restart):"
      echo "  --max-vel <float>        Max velocity (default: 2.0)"
      echo "  --max-acc <float>        Max acceleration (default: 6.0)"
      echo ""
      echo "Execution:"
      echo "  --waypoint-thresh <float>  Proximity to advance (default: 1.5m)"
      echo "  --timeout <int>            Max seconds (default: 120)"
      echo ""
      echo "Flags:"
      echo "  --no-plot                Skip plotting"
      echo "  --dry-run                Print waypoints, don't fly"
      exit 1
    fi
    shift

    # Validate shape
    case "$SHAPE" in
      figure8|circle|square|line) ;;
      *)
        echo "Error: unknown shape '$SHAPE'"
        echo "Valid shapes: figure8, circle, square, line"
        exit 1
        ;;
    esac

    # Parse flags
    TRAJ_MAX_VEL="2.0"
    TRAJ_MAX_ACC="6.0"
    NO_PLOT=false
    DRY_RUN=false
    FLYER_ARGS=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --max-vel)  TRAJ_MAX_VEL="$2"; FLYER_ARGS="$FLYER_ARGS --max-vel $2"; shift 2 ;;
        --max-acc)  TRAJ_MAX_ACC="$2"; FLYER_ARGS="$FLYER_ARGS --max-acc $2"; shift 2 ;;
        --no-plot)  NO_PLOT=true; shift ;;
        --dry-run)  DRY_RUN=true; FLYER_ARGS="$FLYER_ARGS --dry-run"; shift ;;
        --radius|--size|--center-x|--center-y|--num-points|--waypoint-thresh|--timeout)
          FLYER_ARGS="$FLYER_ARGS $1 $2"; shift 2 ;;
        *)
          echo "Error: unknown flag '$1'"
          exit 1
          ;;
      esac
    done

    # Dry run doesn't need sim
    if [ "$DRY_RUN" = "true" ]; then
      run_cmd "docker exec $CONTAINER bash -c 'cd /catkin_ws/src/traj && python3 fly_trajectory.py $SHAPE --results-dir /tmp/traj-dry $FLYER_ARGS'"
      exit 0
    fi

    # Ensure sim is running; restart if max_vel/max_acc differ from defaults
    if [ "$TRAJ_MAX_VEL" != "2.0" ] || [ "$TRAJ_MAX_ACC" != "6.0" ]; then
      echo "Custom planner params detected — restarting sim with max_vel=$TRAJ_MAX_VEL max_acc=$TRAJ_MAX_ACC..."
      run_cmd "docker exec $CONTAINER bash -c 'pkill -f roslaunch; pkill -f rosmaster; pkill -f rosbridge'" 2>/dev/null || true
      sleep 2
      run_cmd "docker exec -d $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && source /catkin_ws/devel/setup.bash && roslaunch ego_planner single_run_in_sim.launch rviz:=false max_vel:=$TRAJ_MAX_VEL max_acc:=$TRAJ_MAX_ACC'"
      echo "Waiting for rosmaster..."
      for i in $(seq 1 15); do
        if sim_running; then break; fi
        sleep 1
      done
      if ! sim_running; then
        echo "Error: simulation failed to start."
        exit 1
      fi
      echo "Simulation restarted."
    elif ! sim_running; then
      echo "Error: simulation is not running."
      echo "Start it with: $0 sim  (or: $0 run)"
      exit 1
    fi

    # Create results dir
    RESULTS_SUBDIR="$(date +%Y%m%d_%H%M%S)_${SHAPE}"
    RESULTS_CONTAINER="/catkin_ws/src/traj/results/$RESULTS_SUBDIR"
    RESULTS_HOST="$SCRIPT_DIR/src/traj/results/$RESULTS_SUBDIR"

    echo "Flying $SHAPE trajectory..."
    run_cmd "docker exec $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && source /catkin_ws/devel/setup.bash && cd /catkin_ws/src/traj && python3 fly_trajectory.py $SHAPE --results-dir $RESULTS_CONTAINER $FLYER_ARGS'"
    FLIGHT_EXIT=$?

    if [ "$NO_PLOT" = "false" ]; then
      # In remote mode, sync results back to the host
      if [ "$LOCAL_MODE" != "true" ]; then
        echo "Syncing results from remote..."
        mkdir -p "$RESULTS_HOST"
        rsync -az "$REMOTE:~/$REMOTE_DIR/src/traj/results/$RESULTS_SUBDIR/" "$RESULTS_HOST/"
      fi

      # Ensure matplotlib is available on host
      if ! python3 -c "import matplotlib" 2>/dev/null; then
        echo "Installing matplotlib..."
        pip3 install matplotlib numpy 2>/dev/null || pip install matplotlib numpy 2>/dev/null || {
          echo "Warning: could not install matplotlib. Skipping plot."
          exit $FLIGHT_EXIT
        }
      fi

      echo "Generating plot..."
      python3 "$SCRIPT_DIR/src/traj/plot_trajectory.py" "$RESULTS_HOST"
    fi

    exit $FLIGHT_EXIT
    ;;

  restart)
    require_container
    shift
    LAUNCH_FILE="${1:-single_run_in_sim.launch}"
    LAUNCH_ARGS="${*:2}"
    if [ -z "$LAUNCH_ARGS" ] && [ "$LAUNCH_FILE" = "single_run_in_sim.launch" ]; then
      LAUNCH_ARGS="rviz:=false"
    fi
    echo "Restarting simulation..."
    run_cmd "docker exec $CONTAINER bash -c 'pkill -f roslaunch; pkill -f rosmaster; pkill -f rosbridge'" 2>/dev/null || true
    sleep 2
    echo "Starting simulation..."
    run_cmd "docker exec -d $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && source /catkin_ws/devel/setup.bash && roslaunch ego_planner $LAUNCH_FILE $LAUNCH_ARGS'"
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
    echo "Simulation restarted."
    # Relaunch rosbridge so existing tunnels reconnect
    echo "Restarting rosbridge..."
    run_cmd "docker exec -d $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && [ -f /catkin_ws/devel/setup.bash ] && source /catkin_ws/devel/setup.bash && roslaunch rosbridge_server rosbridge_websocket.launch'" 2>/dev/null
    sleep 2
    echo "Rosbridge ready on port 9090."
    ;;

  topics)
    require_container
    run_cmd "docker exec $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && source /catkin_ws/devel/setup.bash && rostopic list'"
    ;;

  sub)
    require_container
    shift
    if [ -z "$1" ]; then
      echo "Usage: $0 sub <topic>"
      echo "Example: $0 sub /drone_0_odom_visualization/pose"
      echo ""
      echo "Use '$0 topics' to list available topics."
      exit 1
    fi
    TOPIC_Q="$(printf '%q' "$1")"
    run_cmd_tty "docker exec -it $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && source /catkin_ws/devel/setup.bash && TOPIC=$TOPIC_Q; rostopic echo \"\$TOPIC\" & pid=\$!; trap \"kill \$pid 2>/dev/null\" EXIT INT TERM HUP; wait \$pid'"
    ;;

  hz)
    require_container
    shift
    if [ -z "$1" ]; then
      echo "Usage: $0 hz <topic>"
      echo "Example: $0 hz /drone_0_visual_slam/odom"
      exit 1
    fi
    TOPIC_Q="$(printf '%q' "$1")"
    run_cmd_tty "docker exec -it $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && source /catkin_ws/devel/setup.bash && TOPIC=$TOPIC_Q; rostopic hz \"\$TOPIC\" & pid=\$!; trap \"kill \$pid 2>/dev/null\" EXIT INT TERM HUP; wait \$pid'"
    ;;

  nodes)
    require_container
    run_cmd "docker exec $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && source /catkin_ws/devel/setup.bash && rosnode list'"
    ;;

  logs)
    require_container
    run_cmd_tty "docker exec -it $CONTAINER bash -c 'tail -f /root/.ros/log/latest/*.log'"
    ;;

  stop)
    require_container
    echo "Stopping ROS processes (container will keep running)..."
    run_cmd "docker exec $CONTAINER bash -c 'pkill -f roslaunch; pkill -f rosmaster; pkill -f rosbridge'" 2>/dev/null || true
    echo "ROS processes stopped. Container is still running."
    ;;

  status)
    echo "Image:     $(image_exists && echo 'built' || echo 'not built')"
    echo "Container: $(container_running && echo 'running' || echo 'stopped')"
    echo "Workspace: $(workspace_built && echo 'compiled' || echo 'not compiled')"
    echo "Sim:       $(sim_running && echo 'running' || echo 'stopped')"
    ;;

  rebuild-image)
    echo "Force rebuilding Docker image..."
    run_cmd "cd $REPO_DIR && docker build --no-cache -t $IMAGE_NAME ."
    ;;

  recompile)
    require_container
    echo "Recompiling workspace..."
    run_cmd "docker exec $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && catkin_make --pkg quadrotor_msgs -DCMAKE_BUILD_TYPE=Release -C /catkin_ws'"
    run_cmd "docker exec $CONTAINER bash -c 'source /opt/ros/noetic/setup.bash && catkin_make -DCMAKE_BUILD_TYPE=Release -C /catkin_ws'"
    echo "Done."
    ;;

  shell)
    require_container
    if [ "$LOCAL_MODE" = "true" ]; then
      echo "Opening shell in container..."
      docker exec -it "$CONTAINER" bash
    else
      echo "Opening shell in container on $REMOTE_HOST..."
      run_cmd_tty "docker exec -it $CONTAINER bash"
    fi
    ;;

  *)
    echo "Usage: $0 <command>"
    echo ""
    echo "Quick start:"
    echo "  run              - Do everything: build, up, compile, sim, foxglove tunnel"
    echo "  status           - Show what's currently running"
    echo "  restart          - Kill sim + rosbridge and relaunch"
    echo "  stop             - Stop ROS processes but keep container running"
    echo ""
    echo "Simulation:"
    echo "  goal [x y z]     - Send a goal point to the drone (default: 10 5 1)"
    echo "  traj <shape>     - Fly a trajectory and plot results (figure8, circle, square, line)"
    echo "  sim [launch] [a] - Start simulation (default: single_run_in_sim.launch rviz:=false)"
    echo "  foxglove         - Start rosbridge + tunnel for Foxglove Studio"
    echo ""
    echo "Streaming data:"
    echo "  topics           - List all ROS topics"
    echo "  sub <topic>      - Stream messages from a topic (subscribe)"
    echo "  hz <topic>       - Show publish rate of a topic"
    echo "  nodes            - List running ROS nodes"
    echo "  logs             - Tail ROS log files"
    echo ""
    echo "Infrastructure:"
    echo "  build            - Build the Docker image (skips if already built)"
    echo "  rebuild-image    - Force rebuild the Docker image (--no-cache)"
    echo "  up               - Start the container (skips if already running)"
    echo "  down [--force]   - Stop and remove the container"
    echo "  sync             - Rsync src/ to the server (remote mode only)"
    echo "  recompile        - Force recompile the catkin workspace"
    echo "  exec <cmd>       - Run a command inside the running container"
    echo "  ssh <cmd>        - Run a command on the server (remote mode only)"
    echo "  shell            - Open a shell in the container"
    echo "  setup            - Interactive setup wizard for remote.conf"
    echo ""
    echo "Examples:"
    echo "  $0 run                  # first time: does everything"
    echo "  $0 run                  # again: skips build/up/compile"
    echo "  $0 goal 15 -5 2         # send drone to waypoint"
    echo "  $0 topics               # list all topics"
    echo "  $0 sub /drone_0_visual_slam/odom   # stream odom data"
    echo "  $0 hz /drone_0_visual_slam/odom    # check publish rate"
    echo "  $0 traj figure8           # fly figure-8 and plot"
    echo "  $0 traj circle --radius 4 # fly circle with custom radius"
    echo "  $0 restart              # restart sim after changes"
    echo "  $0 sim other.launch x:=1  # launch custom sim"
    echo "  $0 stop                 # stop ROS, keep container"
    echo "  $0 status               # check what's running"
    exit 1
    ;;
esac
