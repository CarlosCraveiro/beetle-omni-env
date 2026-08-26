###############################################################################
# Beetle-Art-Omni — Simulation Container
# Ubuntu 22.04 + ROS-O (one) + acados v0.5.0
###############################################################################
FROM ubuntu:22.04

# ---------- Prevent interactive prompts ----------
ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=Etc/UTC

SHELL ["/bin/bash", "-c"]

# ---------- Base system packages ----------
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    cmake \
    curl \
    vim \
    tree \
    git \
    gnupg2 \
    lsb-release \
    python3 \
    python3-pip \
    python3-setuptools \
    sudo \
    tzdata \
    wget \
    ca-certificates \
    software-properties-common \
    pkg-config \
    libeigen3-dev \
    && rm -rf /var/lib/apt/lists/*

# ==========================================================================
# 1. Install ROS-O  (replicates configure.sh for Ubuntu 22.04 / jammy)
# ==========================================================================

# --- Add the ROS-O apt repository ---
RUN echo "deb [trusted=yes] https://raw.githubusercontent.com/sugikazu75/ros-o-builder/jammy-one-unstable/repository ./" \
    | tee /etc/apt/sources.list.d/sugikazu75_ros-o-builder.list

RUN apt-get update && apt-get install -y --no-install-recommends \
    python3-pip \
    python3-rosdep2 \
    python3-wstool \
    ros-one-desktop-full \
    ros-one-geodesy \
    ros-one-jsk-recognition-msgs \
    python-is-python3 \
    && rm -rf /var/lib/apt/lists/*

# catkin-tools + catkin-pkg via pip (same as configure.sh)
# catkin-tools 0.9.5 requires catkin_pkg >= 1.0 for find_packages(ignore_markers=...)
# The apt version (0.4.24) is too old, so we upgrade via pip.
RUN pip3 install catkin-tools "catkin-pkg>=1.0"

# --- rosdep setup ---
# Add the custom rosdep source for the ROS-O builder packages
RUN mkdir -p /etc/ros/rosdep/sources.list.d && \
    echo "yaml https://raw.githubusercontent.com/sugikazu75/ros-o-builder/jammy-one-unstable/repository/local.yaml debian" \
    | tee /etc/ros/rosdep/sources.list.d/1-sugikazu75_ros-o-builder.list

# rosdep init + update (rosdep2 may not need explicit init, but be safe)
RUN rosdep init 2>/dev/null || true && rosdep update

# ==========================================================================
# 2. Install acados v0.5.0
# ==========================================================================

RUN git clone https://github.com/acados/acados.git \
    --branch v0.5.0 --recurse-submodules --depth 1 \
    /opt/acados

WORKDIR /opt/acados

RUN mkdir -p build && cd build && \
    cmake \
    -DACADOS_WITH_QPOASES=ON \
    -DACADOS_WITH_OSQP=ON \
    -DACADOS_INSTALL_DIR=/opt/acados \
    .. && \
    make install -j$(nproc)

# --- acados Python interface ---
RUN pip3 install -e /opt/acados/interfaces/acados_template

# --- t_renderer binary (required by acados Python code generation) ---
# Try running a minimal example to auto-download t_renderer for x86_64.
# If that fails, build tera_renderer from source.
ENV ACADOS_SOURCE_DIR=/opt/acados
ENV LD_LIBRARY_PATH="/opt/acados/lib:${LD_LIBRARY_PATH}"

RUN source /opt/ros/one/setup.bash && \
    cd /opt/acados/examples/acados_python/getting_started && \
    python3 minimal_example_ocp.py 2>&1 || true

RUN if [ ! -f /opt/acados/bin/t_renderer ]; then \
    echo ">>> Building t_renderer from source (x86_64)..." && \
    curl https://sh.rustup.rs -sSf | sh -s -- -y && \
    export PATH="$HOME/.cargo/bin:$PATH" && \
    git clone https://github.com/acados/tera_renderer.git \
    --branch v0.0.35 --depth 1 /tmp/tera_renderer && \
    cd /tmp/tera_renderer && \
    cargo build --verbose --release && \
    cp /tmp/tera_renderer/target/release/t_renderer /opt/acados/bin/t_renderer && \
    rm -rf /tmp/tera_renderer $HOME/.cargo $HOME/.rustup && \
    sed -i '/\.cargo\/env/d' $HOME/.bashrc; \
    fi

# ==========================================================================
# 3. Workspace — clone third-party deps + rosdep install
# ==========================================================================

RUN mkdir -p /root/ros_ws/src
WORKDIR /root/ros_ws

# Copy the dev repo (only for dependency resolution during image build;
# at runtime the real source is bind-mounted over this copy)
COPY ros_ws/src/jsk_aerial_robot_dev /root/ros_ws/src/jsk_aerial_robot_dev

# wstool: fetch third-party repos (debian rosinstall — most complete)
RUN source /opt/ros/one/setup.bash && \
    wstool init src 2>/dev/null || true && \
    wstool merge -t src src/jsk_aerial_robot_dev/aerial_robot_debian.rosinstall && \
    wstool update -t src

# rosdep: install all declared ROS dependencies
RUN source /opt/ros/one/setup.bash && \
    rosdep install -y -r --from-paths src --ignore-src --rosdistro one || true

# Extra system deps that rosdep can't resolve for ROS-O (distro "one")
#   libmodbus-dev   → required by leddar_one (sensor_interface)
#   libglfw3-dev    → required by mujoco_ros_control (aerial_robot_3rdparty)
RUN apt-get update && apt-get install -y --no-install-recommends \
    libmodbus-dev \
    libglfw3-dev \
    && rm -rf /var/lib/apt/lists/*

# Python requirements from the project
RUN pip3 install -r /root/ros_ws/src/jsk_aerial_robot_dev/aerial_robot_control/scripts/requirements.txt

# Pin NumPy for ROS-O compatibility (must be <= 1.26.4 for casadi)
RUN pip3 install "numpy<=1.26.4" 2>/dev/null || true

# ==========================================================================
# 4. Entrypoint
# ==========================================================================

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

WORKDIR /root/ros_ws

ENTRYPOINT ["/entrypoint.sh"]
CMD ["bash"]
