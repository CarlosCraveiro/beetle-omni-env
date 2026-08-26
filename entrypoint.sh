#!/bin/bash
set -e

# Source ROS-O
if [ -f /opt/ros/one/setup.bash ]; then
    source /opt/ros/one/setup.bash
fi

# Source catkin workspace (if previously built)
if [ -f /root/ros_ws/devel/setup.bash ]; then
    source /root/ros_ws/devel/setup.bash
fi

# acados env
export ACADOS_SOURCE_DIR=/opt/acados
export LD_LIBRARY_PATH="/opt/acados/lib:${LD_LIBRARY_PATH}"

# Skiplist packages that require unavailable deps (hardware-only, not for simulation)
#   ublox_gps/ublox/ublox_msgs/ublox_serialization → need mavros_msgs (not in ROS-O)
cd /root/ros_ws
catkin config --skiplist ublox_gps ublox ublox_msgs ublox_serialization 2>/dev/null || true
cd - >/dev/null

exec "$@"
