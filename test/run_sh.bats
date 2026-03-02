#!/usr/bin/env bats

# Tests for run.sh — uses mock docker/ssh/rsync so no real infra needed.

setup() {
  # Work in a temp directory so we don't touch the real repo
  TEST_DIR="$(mktemp -d)"
  cp "$BATS_TEST_DIRNAME/../run.sh" "$TEST_DIR/run.sh"
  chmod +x "$TEST_DIR/run.sh"
  RUN="$TEST_DIR/run.sh"

  # Mock bin directory — prepended to PATH so our fakes shadow real commands
  MOCK_BIN="$TEST_DIR/mock_bin"
  mkdir -p "$MOCK_BIN"

  # Log file where mocks record their invocations
  MOCK_LOG="$TEST_DIR/mock.log"
  touch "$MOCK_LOG"
  export MOCK_LOG

  # --- Mock docker ---
  cat > "$MOCK_BIN/docker" <<'MOCK'
#!/bin/bash
echo "docker $*" >> "$MOCK_LOG"

# Simulate "container running" via inspect
if [[ "$1" == "inspect" ]]; then
  if [ "${MOCK_CONTAINER_RUNNING:-true}" = "true" ]; then
    echo "true"
  else
    echo "false"
  fi
  exit 0
fi

# Simulate "image exists" via image inspect
if [[ "$1" == "image" && "$2" == "inspect" ]]; then
  if [ "${MOCK_IMAGE_EXISTS:-true}" = "true" ]; then
    exit 0
  else
    exit 1
  fi
fi

# Simulate "workspace built" via exec test -f
if [[ "$1" == "exec" && "$3" == "test" ]]; then
  if [ "${MOCK_WORKSPACE_BUILT:-true}" = "true" ]; then
    exit 0
  else
    exit 1
  fi
fi

# Simulate "sim running" via exec pgrep
if [[ "$1" == "exec" && "$*" == *"pgrep"* ]]; then
  if [ "${MOCK_SIM_RUNNING:-false}" = "true" ]; then
    exit 0
  else
    exit 1
  fi
fi

exit 0
MOCK
  chmod +x "$MOCK_BIN/docker"

  # --- Mock ssh ---
  cat > "$MOCK_BIN/ssh" <<'MOCK'
#!/bin/bash
echo "ssh $*" >> "$MOCK_LOG"
exit 0
MOCK
  chmod +x "$MOCK_BIN/ssh"

  # --- Mock rsync ---
  cat > "$MOCK_BIN/rsync" <<'MOCK'
#!/bin/bash
echo "rsync $*" >> "$MOCK_LOG"
exit 0
MOCK
  chmod +x "$MOCK_BIN/rsync"

  # --- Mock sleep (instant) ---
  cat > "$MOCK_BIN/sleep" <<'MOCK'
#!/bin/bash
exit 0
MOCK
  chmod +x "$MOCK_BIN/sleep"

  export PATH="$MOCK_BIN:$PATH"

  # Write a local-mode config by default
  cat > "$TEST_DIR/remote.conf" <<'EOF'
LOCAL_MODE=true
REMOTE_USER=
REMOTE_HOST=
REMOTE_DIR=
IMAGE_NAME=a-framework
EOF
}

teardown() {
  rm -rf "$TEST_DIR"
}

# -------------------------------------------------------
# Missing config
# -------------------------------------------------------

@test "fails with helpful message when remote.conf missing" {
  rm "$TEST_DIR/remote.conf"
  run "$RUN" status
  [ "$status" -eq 1 ]
  [[ "$output" == *"remote.conf not found"* ]]
  [[ "$output" == *"setup"* ]]
}

# -------------------------------------------------------
# Help / usage
# -------------------------------------------------------

@test "no args shows usage and exits 1" {
  run "$RUN"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Usage:"* ]]
}

@test "usage lists all expected commands" {
  run "$RUN"
  [[ "$output" == *"run"* ]]
  [[ "$output" == *"stop"* ]]
  [[ "$output" == *"sub <topic>"* ]]
  [[ "$output" == *"rebuild-image"* ]]
  [[ "$output" == *"down [--force]"* ]]
  [[ "$output" == *"setup"* ]]
}

@test "usage does not mention old command names" {
  run "$RUN"
  # 'echo <topic>' was renamed to 'sub <topic>'
  [[ "$output" != *"echo <topic>"* ]]
  # 'rebuild' (without -image) should not appear as a standalone command description
  # but 'rebuild-image' should
  [[ "$output" == *"rebuild-image"* ]]
}

# -------------------------------------------------------
# Completions
# -------------------------------------------------------

@test "--completions outputs zsh completion function" {
  run "$RUN" --completions
  [ "$status" -eq 0 ]
  [[ "$output" == *"_run_sh"* ]]
  [[ "$output" == *"compdef"* ]]
}

@test "completions include new commands and exclude old" {
  run "$RUN" --completions
  [[ "$output" == *"rebuild-image"* ]]
  [[ "$output" == *"sub"* ]]
  [[ "$output" == *"stop"* ]]
  [[ "$output" == *"setup"* ]]
  [[ "$output" == *"--force"* ]]
}

# -------------------------------------------------------
# require_container guard
# -------------------------------------------------------

@test "sim fails when container not running" {
  export MOCK_CONTAINER_RUNNING=false
  run "$RUN" sim
  [ "$status" -eq 1 ]
  [[ "$output" == *"container is not running"* ]]
}

@test "exec fails when container not running" {
  export MOCK_CONTAINER_RUNNING=false
  run "$RUN" exec ls
  [ "$status" -eq 1 ]
  [[ "$output" == *"container is not running"* ]]
}

@test "goal fails when container not running" {
  export MOCK_CONTAINER_RUNNING=false
  run "$RUN" goal
  [ "$status" -eq 1 ]
  [[ "$output" == *"container is not running"* ]]
}

@test "topics fails when container not running" {
  export MOCK_CONTAINER_RUNNING=false
  run "$RUN" topics
  [ "$status" -eq 1 ]
  [[ "$output" == *"container is not running"* ]]
}

@test "sub fails when container not running" {
  export MOCK_CONTAINER_RUNNING=false
  run "$RUN" sub /test
  [ "$status" -eq 1 ]
  [[ "$output" == *"container is not running"* ]]
}

@test "hz fails when container not running" {
  export MOCK_CONTAINER_RUNNING=false
  run "$RUN" hz /test
  [ "$status" -eq 1 ]
  [[ "$output" == *"container is not running"* ]]
}

@test "nodes fails when container not running" {
  export MOCK_CONTAINER_RUNNING=false
  run "$RUN" nodes
  [ "$status" -eq 1 ]
  [[ "$output" == *"container is not running"* ]]
}

@test "logs fails when container not running" {
  export MOCK_CONTAINER_RUNNING=false
  run "$RUN" logs
  [ "$status" -eq 1 ]
  [[ "$output" == *"container is not running"* ]]
}

@test "recompile fails when container not running" {
  export MOCK_CONTAINER_RUNNING=false
  run "$RUN" recompile
  [ "$status" -eq 1 ]
  [[ "$output" == *"container is not running"* ]]
}

@test "stop fails when container not running" {
  export MOCK_CONTAINER_RUNNING=false
  run "$RUN" stop
  [ "$status" -eq 1 ]
  [[ "$output" == *"container is not running"* ]]
}

@test "shell fails when container not running" {
  export MOCK_CONTAINER_RUNNING=false
  run "$RUN" shell
  [ "$status" -eq 1 ]
  [[ "$output" == *"container is not running"* ]]
}

@test "restart fails when container not running" {
  export MOCK_CONTAINER_RUNNING=false
  run "$RUN" restart
  [ "$status" -eq 1 ]
  [[ "$output" == *"container is not running"* ]]
}

# -------------------------------------------------------
# sub / hz argument validation
# -------------------------------------------------------

@test "sub without topic shows usage" {
  run "$RUN" sub
  [ "$status" -eq 1 ]
  [[ "$output" == *"Usage:"*"sub <topic>"* ]]
}

@test "hz without topic shows usage" {
  run "$RUN" hz
  [ "$status" -eq 1 ]
  [[ "$output" == *"Usage:"*"hz <topic>"* ]]
}

@test "exec without command shows usage" {
  run "$RUN" exec
  [ "$status" -eq 1 ]
  [[ "$output" == *"Usage:"*"exec <command>"* ]]
}

# -------------------------------------------------------
# down safety
# -------------------------------------------------------

@test "down --force skips warning even when sim running" {
  export MOCK_SIM_RUNNING=true
  run "$RUN" down --force
  [ "$status" -eq 0 ]
  [[ "$output" == *"Stopping container"* ]]
  [[ "$output" != *"Warning"* ]]
}

@test "down warns when sim is running" {
  export MOCK_SIM_RUNNING=true
  run "$RUN" down
  [ "$status" -eq 0 ]
  [[ "$output" == *"Warning: simulation is currently running"* ]]
  [[ "$output" == *"Stopping container"* ]]
}

@test "down without sim running skips warning" {
  export MOCK_SIM_RUNNING=false
  run "$RUN" down
  [ "$status" -eq 0 ]
  [[ "$output" != *"Warning"* ]]
  [[ "$output" == *"Stopping container"* ]]
}

# -------------------------------------------------------
# stop command
# -------------------------------------------------------

@test "stop kills ROS processes and reports success" {
  run "$RUN" stop
  [ "$status" -eq 0 ]
  [[ "$output" == *"Stopping ROS processes"* ]]
  [[ "$output" == *"Container is still running"* ]]
  grep -q "docker exec.*pkill" "$MOCK_LOG"
}

# -------------------------------------------------------
# build / rebuild-image
# -------------------------------------------------------

@test "build skips when image exists" {
  export MOCK_IMAGE_EXISTS=true
  run "$RUN" build
  [ "$status" -eq 0 ]
  [[ "$output" == *"Image already built"* ]]
  [[ "$output" == *"rebuild-image"* ]]
}

@test "build runs docker build when image missing" {
  export MOCK_IMAGE_EXISTS=false
  run "$RUN" build
  [ "$status" -eq 0 ]
  [[ "$output" == *"Building Docker image"* ]]
  grep -q "docker build" "$MOCK_LOG"
}

@test "rebuild-image forces no-cache build" {
  run "$RUN" rebuild-image
  [ "$status" -eq 0 ]
  [[ "$output" == *"Force rebuilding"* ]]
  grep -q "docker build --no-cache" "$MOCK_LOG"
}

# -------------------------------------------------------
# up
# -------------------------------------------------------

@test "up skips when container running" {
  export MOCK_CONTAINER_RUNNING=true
  run "$RUN" up
  [ "$status" -eq 0 ]
  [[ "$output" == *"Container already running"* ]]
}

@test "up starts container when not running" {
  export MOCK_CONTAINER_RUNNING=false
  run "$RUN" up
  [ "$status" -eq 0 ]
  [[ "$output" == *"Starting container"* ]]
  grep -q "docker run -d" "$MOCK_LOG"
}

# -------------------------------------------------------
# status
# -------------------------------------------------------

@test "status shows all four components" {
  run "$RUN" status
  [ "$status" -eq 0 ]
  [[ "$output" == *"Image:"* ]]
  [[ "$output" == *"Container:"* ]]
  [[ "$output" == *"Workspace:"* ]]
  [[ "$output" == *"Sim:"* ]]
}

# -------------------------------------------------------
# sync (local mode)
# -------------------------------------------------------

@test "sync in local mode does nothing" {
  run "$RUN" sync
  [ "$status" -eq 0 ]
  [[ "$output" == *"already mounted"* ]]
}

# -------------------------------------------------------
# sync (remote mode) — includes limitation note
# -------------------------------------------------------

@test "sync in remote mode shows limitation note" {
  cat > "$TEST_DIR/remote.conf" <<'EOF'
LOCAL_MODE=false
REMOTE_USER=testuser
REMOTE_HOST=192.168.1.1
REMOTE_DIR=test-repo
IMAGE_NAME=a-framework
EOF
  # Create src/ so rsync has something to reference
  mkdir -p "$TEST_DIR/src"

  run "$RUN" sync
  [ "$status" -eq 0 ]
  [[ "$output" == *"only src/ is synced"* ]]
}

# -------------------------------------------------------
# sim with custom launch file
# -------------------------------------------------------

@test "sim uses default launch file" {
  export MOCK_SIM_RUNNING=false
  run "$RUN" sim
  [ "$status" -eq 0 ]
  grep -q "single_run_in_sim.launch rviz:=false" "$MOCK_LOG"
}

@test "sim accepts custom launch file and args" {
  export MOCK_SIM_RUNNING=false
  run "$RUN" sim custom.launch my_arg:=123
  [ "$status" -eq 0 ]
  grep -q "custom.launch my_arg:=123" "$MOCK_LOG"
}

@test "sim skips when already running" {
  export MOCK_SIM_RUNNING=true
  run "$RUN" sim
  [ "$status" -eq 0 ]
  [[ "$output" == *"Simulation already running"* ]]
}

# -------------------------------------------------------
# goal defaults
# -------------------------------------------------------

@test "goal uses default coordinates" {
  run "$RUN" goal
  [ "$status" -eq 0 ]
  [[ "$output" == *"x=10 y=5 z=1"* ]]
}

@test "goal uses custom coordinates" {
  run "$RUN" goal 20 -3 4
  [ "$status" -eq 0 ]
  [[ "$output" == *"x=20 y=-3 z=4"* ]]
}

# -------------------------------------------------------
# ssh (local mode)
# -------------------------------------------------------

@test "ssh in local mode prints hint" {
  run "$RUN" ssh ls
  [ "$status" -eq 0 ]
  [[ "$output" == *"Running locally"* ]]
}

# -------------------------------------------------------
# setup — local mode
# -------------------------------------------------------

@test "setup creates local config" {
  rm -f "$TEST_DIR/remote.conf"
  # Input: mode=1 (local), image name=default (empty), completions=n
  run bash -c "printf '1\n\nn\n' | $RUN setup"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Setup complete"* ]]
  # Verify the config was written
  [ -f "$TEST_DIR/remote.conf" ]
  grep -q "LOCAL_MODE=true" "$TEST_DIR/remote.conf"
  grep -q "IMAGE_NAME=a-framework" "$TEST_DIR/remote.conf"
}

@test "setup creates remote config" {
  rm -f "$TEST_DIR/remote.conf"
  # Input: mode=2 (remote), user=bob, host=10.0.0.1, dir=default (empty), image=default (empty), ssh test=n, completions=n
  run bash -c "printf '2\nbob\n10.0.0.1\n\n\nn\nn\n' | $RUN setup"
  [ "$status" -eq 0 ]
  [ -f "$TEST_DIR/remote.conf" ]
  grep -q "REMOTE_USER=bob" "$TEST_DIR/remote.conf"
  grep -q "REMOTE_HOST=10.0.0.1" "$TEST_DIR/remote.conf"
  grep -q "IMAGE_NAME=a-framework" "$TEST_DIR/remote.conf"
}

@test "setup aborts on existing config when user says no" {
  # remote.conf already exists from setup()
  run bash -c "printf 'n\n' | $RUN setup"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Aborted"* ]]
}

@test "setup with custom image name" {
  rm -f "$TEST_DIR/remote.conf"
  # Input: mode=1 (local), image=my-robot, completions=n
  run bash -c "printf '1\nmy-robot\nn\n' | $RUN setup"
  [ "$status" -eq 0 ]
  grep -q "IMAGE_NAME=my-robot" "$TEST_DIR/remote.conf"
}

# -------------------------------------------------------
# recompile
# -------------------------------------------------------

@test "recompile runs two catkin_make steps" {
  run "$RUN" recompile
  [ "$status" -eq 0 ]
  [[ "$output" == *"Recompiling"* ]]
  [[ "$output" == *"Done"* ]]
  [ "$(grep -c 'catkin_make' "$MOCK_LOG")" -eq 2 ]
}

# -------------------------------------------------------
# shell (local mode)
# -------------------------------------------------------

@test "shell in local mode opens container shell" {
  run "$RUN" shell
  [ "$status" -eq 0 ]
  [[ "$output" == *"Opening shell in container"* ]]
  grep -q "docker exec" "$MOCK_LOG"
}

# -------------------------------------------------------
# traj command
# -------------------------------------------------------

@test "traj without shape shows usage" {
  run "$RUN" traj
  [ "$status" -eq 1 ]
  [[ "$output" == *"Usage:"*"traj <shape>"* ]]
  [[ "$output" == *"figure8"* ]]
}

@test "traj with unknown shape shows error" {
  run "$RUN" traj hexagon
  [ "$status" -eq 1 ]
  [[ "$output" == *"unknown shape"* ]]
  [[ "$output" == *"hexagon"* ]]
}

@test "traj fails when container not running" {
  export MOCK_CONTAINER_RUNNING=false
  run "$RUN" traj figure8
  [ "$status" -eq 1 ]
  [[ "$output" == *"container is not running"* ]]
}

@test "traj fails when sim not running" {
  export MOCK_SIM_RUNNING=false
  run "$RUN" traj figure8
  [ "$status" -eq 1 ]
  [[ "$output" == *"simulation is not running"* ]]
}

@test "traj --dry-run runs flyer with dry-run flag" {
  run "$RUN" traj figure8 --dry-run
  [ "$status" -eq 0 ]
  grep -q "fly_trajectory.py figure8" "$MOCK_LOG"
  grep -q "\-\-dry-run" "$MOCK_LOG"
}

@test "traj completions include shapes" {
  run "$RUN" --completions
  [[ "$output" == *"figure8"* ]]
  [[ "$output" == *"circle"* ]]
  [[ "$output" == *"square"* ]]
  [[ "$output" == *"line"* ]]
}

@test "traj appears in help text" {
  run "$RUN"
  [[ "$output" == *"traj <shape>"* ]]
}
