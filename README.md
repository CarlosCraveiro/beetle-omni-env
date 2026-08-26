# Beetle-Art-Omni Environment

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Dockerized simulation environment for reproducing the **Beetle-Art-Omni** aerial robot at [CROB — USP](https://www.crob.usp.br/). Built on **ROS-O (one)**, **acados v0.5.0** (NMPC), and **NVIDIA GPU** passthrough via Docker.

> **Note:** The robot source code lives in a separate repository
> ([jsk_aerial_robot_dev](https://github.com/AnnaVrg/jsk_aerial_robot_dev)),
> included here as a **git submodule**. This repository provides the
> containerized infrastructure to build and run the simulation. As the project
> matures, additional application packages will be created as separate
> repositories.

---

## Table of Contents

- [Repository Structure](#repository-structure)
- [Prerequisites](#prerequisites)
- [GPU Adaptation Guide](#gpu-adaptation-guide)
- [Quick Start](#quick-start)
- [Running the Simulation](#running-the-simulation)
- [Submodule Management](#submodule-management)
- [Technical Details](#technical-details)
- [Troubleshooting](#troubleshooting)
- [License](#license)

---

## Repository Structure

```
beetle-omni-env/
├── Dockerfile                 # Ubuntu 22.04 + ROS-O + acados v0.5.0
├── docker-compose.yml         # Orchestration: volumes, NVIDIA GPU, X11
├── entrypoint.sh              # Auto-sources ROS-O, catkin workspace, acados
├── .dockerignore
├── .gitignore
├── LICENSE
├── README.md
├── README-pt-br.md
└── ros_ws/
    └── src/
        └── jsk_aerial_robot_dev/   ← Git submodule (source code)
```

**Inside the Docker container**, the workspace expands to:

```
/root/ros_ws/
├── src/
│   ├── jsk_aerial_robot_dev/      ← BIND MOUNT (editable from host)
│   ├── aerial_robot_3rdparty/     ← Baked in image (wstool)
│   ├── kalman_filter/             ← Baked in image (wstool)
│   ├── sensor_interface/          ← Baked in image (wstool)
│   └── ...                        ← Other wstool dependencies
├── build/                         ← NAMED VOLUME (compilation cache)
├── devel/                         ← NAMED VOLUME (built packages)
└── logs/                          ← NAMED VOLUME (catkin logs)
```

---

## Prerequisites

| Requirement | Minimum Version | Notes |
|---|---|---|
| **Operating System** | Ubuntu 22.04 LTS | Host machine |
| **Docker Engine** | 20.10+ | [Install Docker](https://docs.docker.com/engine/install/ubuntu/) |
| **Docker Compose** | v2.0+ | Included with Docker Engine |
| **NVIDIA GPU** | Any CUDA-capable | Proprietary drivers must be installed |
| **NVIDIA Driver** | 525+ | Check with `nvidia-smi` |
| **nvidia-container-toolkit** | Latest | See [installation below](#installing-nvidia-container-toolkit) |

### Installing nvidia-container-toolkit

If you don't have it installed yet:

```bash
# Add the NVIDIA repository
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey \
  | sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg

curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list \
  | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' \
  | sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list

sudo apt-get update
sudo apt-get install -y nvidia-container-toolkit

# Configure Docker to use the NVIDIA runtime
sudo nvidia-ctk runtime configure --runtime=docker
sudo systemctl restart docker
```

Verify it works:

```bash
docker run --rm --gpus all nvidia/cuda:12.0.0-base-ubuntu22.04 nvidia-smi
```

---

## GPU Adaptation Guide

The `docker-compose.yml` file is pre-configured for an NVIDIA GPU. This section
explains how to adapt it for **your specific hardware**.

### 1. Check your GPU

```bash
nvidia-smi
```

This shows your GPU model, driver version, and available memory.

### 2. Understanding the GPU configuration

The relevant block in `docker-compose.yml`:

```yaml
deploy:
  resources:
    reservations:
      devices:
        - driver: nvidia
          count: all            # How many GPUs to expose
          capabilities: [gpu, utility, compute, graphics, display]
```

And the environment variables:

```yaml
environment:
  - NVIDIA_VISIBLE_DEVICES=all
  - NVIDIA_DRIVER_CAPABILITIES=all
```

### 3. Adapting for your GPU

#### Single GPU systems (most common)

No changes needed — `count: all` works for single-GPU machines (desktops,
laptops with dedicated NVIDIA GPUs).

#### Multi-GPU systems

If you have multiple GPUs and want to use a specific one:

```yaml
# Option A: Use only the first GPU
devices:
  - driver: nvidia
    count: 1
    capabilities: [gpu, utility, compute, graphics, display]

# Option B: Select by GPU index
# Set in the environment section:
environment:
  - NVIDIA_VISIBLE_DEVICES=0       # Use GPU 0 only
```

To find GPU indices: `nvidia-smi -L`

#### Laptop GPUs (NVIDIA Optimus / hybrid graphics)

Laptops with NVIDIA Optimus (Intel + NVIDIA) need the NVIDIA GPU to be the
active renderer. Ensure:

1. Your NVIDIA driver is in "Performance Mode" or "NVIDIA only" (check via
   `nvidia-settings` or your distro's GPU switching tool, e.g., `prime-select`).
2. The `nvidia-container-toolkit` is installed as described above.
3. The configuration in `docker-compose.yml` works as-is — no changes needed.

#### Data center GPUs (A100, H100, etc.)

These GPUs typically don't have display outputs. If you only need computation
(no Gazebo GUI):

```yaml
capabilities: [gpu, utility, compute]  # Remove 'graphics' and 'display'
```

For headless simulation, use:

```bash
roslaunch beetle_omni bringup_nmpc_omni.launch real_machine:=false simulation:=True headless:=True nmpc_mode:=0
```

#### AMD GPUs

This environment is **NVIDIA-only**. AMD GPU support would require replacing
the NVIDIA container toolkit with [ROCm](https://rocm.docs.amd.com/) and
significant Dockerfile changes. This is not currently supported.

---

## Quick Start

### 1. Clone the repository

```bash
git clone --recurse-submodules git@github.com:CarlosCraveiro/beetle-omni-env.git
cd beetle-omni-env
```

If you already cloned without `--recurse-submodules`:

```bash
git submodule update --init --recursive
```

### 2. Build the Docker image

```bash
docker compose build
```

> **Note:** The first build takes a long time — it installs ROS-O, compiles
> acados from source, clones third-party repos via wstool, and resolves rosdep
> dependencies. Subsequent builds use Docker's layer cache.

### 3. Allow X11 forwarding (for Gazebo / RViz GUI)

```bash
xhost +local:docker
```

### 4. Start the container

```bash
docker compose run beetle_omni
```

You will be dropped into a bash shell inside the container at `/root/ros_ws`,
with ROS-O and acados already sourced.

### 5. First catkin build

Inside the container:

```bash
catkin build
```

> **Important — First build only:** Before the first `catkin build`, you need
> to uncomment the NMPC model list in
> `src/jsk_aerial_robot_dev/aerial_robot_control/scripts/nmpc/gen_nmpc_code_all.sh`.
> This generates the acados solver code. After the build succeeds, comment them
> back. See
> [Step 3 in the robot README](ros_ws/src/jsk_aerial_robot_dev/robots/beetle_omni/README.md)
> for details.

---

## Running the Simulation

### Terminal 1 — Launch the simulation

```bash
source devel/setup.bash
roslaunch beetle_omni bringup_nmpc_omni.launch real_machine:=false simulation:=True headless:=False nmpc_mode:=0
```

### Terminal 2 — Keyboard control

Open another terminal into the same container:

```bash
docker exec -it beetle_omni_sim bash
```

Inside:

```bash
source devel/setup.bash
rosrun aerial_robot_base keyboard_command.py
```

- Press `r` to arm the motors
- Press `t` to take off

### Terminal 3 — Send trajectory (after hovering)

Once the main terminal prints **"Hovering"**:

```bash
docker exec -it beetle_omni_sim bash
source devel/setup.bash
rosrun aerial_robot_planning mpc_smach_node.py beetle1
```

Choose the desired trajectory from the menu.

---

## Submodule Management

The source code at `ros_ws/src/jsk_aerial_robot_dev` is a git submodule
pointing to
[AnnaVrg/jsk_aerial_robot_dev](https://github.com/AnnaVrg/jsk_aerial_robot_dev)
on branch `develop/MPC_tilt_mt`.

### Update to the latest commit

```bash
cd ros_ws/src/jsk_aerial_robot_dev
git pull origin develop/MPC_tilt_mt
cd ../../..
git add ros_ws/src/jsk_aerial_robot_dev
git commit -m "Update jsk_aerial_robot_dev submodule"
```

### Initialize nested submodules

The `jsk_aerial_robot_dev` repo itself has a submodule (`gazebo_model`) that
requires SSH access to `ut-dragon-lab/gazebo_model`. If you have access:

```bash
cd ros_ws/src/jsk_aerial_robot_dev
git submodule update --init --recursive
```

---

## Technical Details

| Component | Details |
|---|---|
| **Base image** | `ubuntu:22.04` |
| **ROS distribution** | ROS-O (one) — `ros-one-desktop-full` |
| **acados** | v0.5.0 with QPOASES + OSQP solvers |
| **acados location** | `/opt/acados` (inside container) |
| **t_renderer** | Auto-downloaded or built from source (tera_renderer v0.0.35) |
| **Python interface** | Installed via `pip install -e /opt/acados/interfaces/acados_template` |
| **rosinstall** | `aerial_robot_debian.rosinstall` (most complete) |
| **NumPy** | Pinned to `<= 1.26.4` for casadi compatibility |
| **Catkin skiplist** | `ublox_gps`, `ublox`, `ublox_msgs`, `ublox_serialization` (hardware-only) |

### Environment variables (set by entrypoint)

```bash
ACADOS_SOURCE_DIR=/opt/acados
LD_LIBRARY_PATH=/opt/acados/lib:$LD_LIBRARY_PATH
```

---

## Troubleshooting

### X11 forwarding not working (no GUI)

```bash
# On the host, allow Docker to connect to X11
xhost +local:docker

# Verify DISPLAY is set
echo $DISPLAY   # Should be :0 or :1
```

If using Wayland, you may need `xwayland` or set `GDK_BACKEND=x11`.

### GPU not detected inside container

```bash
# Test GPU access
docker run --rm --gpus all nvidia/cuda:12.0.0-base-ubuntu22.04 nvidia-smi

# If it fails, ensure nvidia-container-toolkit is installed and Docker restarted
sudo nvidia-ctk runtime configure --runtime=docker
sudo systemctl restart docker
```

### catkin build fails with jobserver errors

This is a known intermittent issue with parallel builds. Simply run
`catkin build` again.

### NumPy version conflicts

ROS-O and casadi require specific NumPy versions. The Dockerfile pins
`numpy <= 1.26.4`. If you encounter version errors inside the container:

```bash
pip3 install "numpy<=1.26.4"
```

### Cleaning the build cache

To start a fresh catkin build from scratch:

```bash
# On the host
docker compose down -v    # Removes named volumes (build, devel, logs)
docker compose run beetle_omni
# Inside container
catkin build
```

---

## License

This project is licensed under the [MIT License](LICENSE).

The [jsk_aerial_robot_dev](https://github.com/AnnaVrg/jsk_aerial_robot_dev)
submodule has its own license — please refer to its repository.
