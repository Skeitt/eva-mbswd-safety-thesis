#!/bin/bash
# HIL: replay of the black-box scenarios S01-S15 on the Raspberry Pi 5 of the ROV,
# with the real 12 V enable on GPIO 17, recording every topic of the domain in a
# rosbag next to the replayer run. Run it on the Pi.
#
#   EVA_HIL_WS     colcon workspace of eva_ros2 with eva_safety and eva_power built
#                  (default ~/firmware/eva_safety_hil)
#   EVA_ROS_SETUP  ROS 2 setup file (default ~/ros2_jazzy/install/setup.bash)
#   EVA_HIL_OUT    output folder (default ~/hil_runs)
#   EVA_HIL_BAG    1 to record a rosbag (default), 0 to skip it
# Extra arguments go to the replayer, e.g. --only S04,S11.
set -e
ws=${EVA_HIL_WS:-$HOME/firmware/eva_safety_hil}
out=${EVA_HIL_OUT:-$HOME/hil_runs}
source "${EVA_ROS_SETUP:-$HOME/ros2_jazzy/install/setup.bash}"
source "$ws/install/setup.bash"
# Only nodes of this board in the ROS domain.
export ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST
# The replayer starts its own supervisor and power board node for every scenario:
# the on-board software must not be running (same topics, same GPIO line).
if systemctl is-active --quiet eva-ros2; then echo "eva-ros2.service is running: stop it first"; exit 1; fi
if pgrep -f power_board_node > /dev/null; then echo "a power_board_node is running: stop it first"; exit 1; fi
mkdir -p "$out"
stamp=$(date +%Y%m%d_%H%M%S)
bag=$out/bag_$stamp
echo "clock: $(date)  commit: $(git -C "$ws" log --oneline -1)"
echo "GPIO before: $(pinctrl get 17)"
if [ "${EVA_HIL_BAG:-1}" = 1 ]; then
  ros2 bag record -a -s mcap --include-hidden-topics -o "$bag" > "$out/bag_$stamp.log" 2>&1 &
  bag_pid=$!
  sleep 3
fi
set +e
ros2 run eva_safety scenario_replayer.py --hardware gpio \
  --params-file "$ws/src/eva_bringup/config/safety.yaml" \
  --out "$out" "$@" 2>&1 | tee "$out/replayer_$stamp.log"
status=${PIPESTATUS[0]}
sleep 2
if [ -n "$bag_pid" ]; then
  # SIGTERM: a background job of a non-interactive bash ignores SIGINT.
  kill -TERM "$bag_pid"; wait "$bag_pid"
  echo "rosbag: $bag"
  ros2 bag info "$bag" | head -12
fi
echo "GPIO after: $(pinctrl get 17)"
echo "replayer exit code: $status"
exit $status
