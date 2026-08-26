# Beetle-Art-Omni Environment

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Ambiente de simulação Dockerizado para reprodução do robô aéreo **Beetle-Art-Omni** no [CROB — USP](https://www.crob.usp.br/). Construído sobre **ROS-O (one)**, **acados v0.5.0** (NMPC), e passthrough de **GPU NVIDIA** via Docker.

> **Nota:** O código-fonte do robô está em um repositório separado
> ([jsk_aerial_robot_dev](https://github.com/AnnaVrg/jsk_aerial_robot_dev)),
> incluído aqui como **submódulo git**. Este repositório fornece a
> infraestrutura containerizada para compilar e executar a simulação. À medida
> que o projeto evoluir, pacotes de aplicação adicionais serão criados como
> repositórios separados.

---

## Índice

- [Estrutura do Repositório](#estrutura-do-repositório)
- [Pré-requisitos](#pré-requisitos)
- [Guia de Adaptação de GPU](#guia-de-adaptação-de-gpu)
- [Início Rápido](#início-rápido)
- [Executando a Simulação](#executando-a-simulação)
- [Gerenciamento do Submódulo](#gerenciamento-do-submódulo)
- [Detalhes Técnicos](#detalhes-técnicos)
- [Resolução de Problemas](#resolução-de-problemas)
- [Licença](#licença)

---

## Estrutura do Repositório

```
beetle-omni-env/
├── Dockerfile                 # Ubuntu 22.04 + ROS-O + acados v0.5.0
├── docker-compose.yml         # Orquestração: volumes, GPU NVIDIA, X11
├── entrypoint.sh              # Auto-source de ROS-O, workspace catkin, acados
├── .dockerignore
├── .gitignore
├── LICENSE
├── README.md
├── README-pt-br.md
└── ros_ws/
    └── src/
        └── jsk_aerial_robot_dev/   ← Submódulo Git (código-fonte)
```

**Dentro do container Docker**, o workspace se expande para:

```
/root/ros_ws/
├── src/
│   ├── jsk_aerial_robot_dev/      ← BIND MOUNT (editável a partir do host)
│   ├── aerial_robot_3rdparty/     ← Embutido na imagem (wstool)
│   ├── kalman_filter/             ← Embutido na imagem (wstool)
│   ├── sensor_interface/          ← Embutido na imagem (wstool)
│   └── ...                        ← Outras dependências do wstool
├── build/                         ← NAMED VOLUME (cache de compilação)
├── devel/                         ← NAMED VOLUME (pacotes compilados)
└── logs/                          ← NAMED VOLUME (logs do catkin)
```

---

## Pré-requisitos

| Requisito | Versão Mínima | Observações |
|---|---|---|
| **Sistema Operacional** | Ubuntu 22.04 LTS | Máquina host |
| **Docker Engine** | 20.10+ | [Instalar Docker](https://docs.docker.com/engine/install/ubuntu/) |
| **Docker Compose** | v2.0+ | Incluído com o Docker Engine |
| **GPU NVIDIA** | Qualquer com suporte CUDA | Drivers proprietários devem estar instalados |
| **Driver NVIDIA** | 525+ | Verifique com `nvidia-smi` |
| **nvidia-container-toolkit** | Mais recente | Veja [instalação abaixo](#instalando-nvidia-container-toolkit) |

### Instalando nvidia-container-toolkit

Se você ainda não tem instalado:

```bash
# Adicionar o repositório NVIDIA
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey \
  | sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg

curl -s -L https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list \
  | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' \
  | sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list

sudo apt-get update
sudo apt-get install -y nvidia-container-toolkit

# Configurar o Docker para usar o runtime NVIDIA
sudo nvidia-ctk runtime configure --runtime=docker
sudo systemctl restart docker
```

Verificar se funciona:

```bash
docker run --rm --gpus all nvidia/cuda:12.0.0-base-ubuntu22.04 nvidia-smi
```

---

## Guia de Adaptação de GPU

O arquivo `docker-compose.yml` vem pré-configurado para uma GPU NVIDIA. Esta
seção explica como adaptá-lo para o **seu hardware específico**.

### 1. Verifique sua GPU

```bash
nvidia-smi
```

Isso mostra o modelo da sua GPU, versão do driver e memória disponível.

### 2. Entendendo a configuração de GPU

O bloco relevante no `docker-compose.yml`:

```yaml
deploy:
  resources:
    reservations:
      devices:
        - driver: nvidia
          count: all            # Quantas GPUs expor
          capabilities: [gpu, utility, compute, graphics, display]
```

E as variáveis de ambiente:

```yaml
environment:
  - NVIDIA_VISIBLE_DEVICES=all
  - NVIDIA_DRIVER_CAPABILITIES=all
```

### 3. Adaptando para sua GPU

#### Sistemas com GPU única (mais comum)

Nenhuma alteração necessária — `count: all` funciona para máquinas com uma
única GPU (desktops, laptops com GPU NVIDIA dedicada).

#### Sistemas com múltiplas GPUs

Se você tem múltiplas GPUs e quer usar uma específica:

```yaml
# Opção A: Usar apenas a primeira GPU
devices:
  - driver: nvidia
    count: 1
    capabilities: [gpu, utility, compute, graphics, display]

# Opção B: Selecionar por índice da GPU
# Definir na seção de environment:
environment:
  - NVIDIA_VISIBLE_DEVICES=0       # Usar apenas GPU 0
```

Para encontrar os índices das GPUs: `nvidia-smi -L`

#### GPUs de laptop (NVIDIA Optimus / gráficos híbridos)

Laptops com NVIDIA Optimus (Intel + NVIDIA) precisam que a GPU NVIDIA seja o
renderizador ativo. Certifique-se de que:

1. O driver NVIDIA está em "Modo Performance" ou "Somente NVIDIA" (verifique
   via `nvidia-settings` ou a ferramenta de alternância de GPU da sua distro,
   ex.: `prime-select`).
2. O `nvidia-container-toolkit` está instalado conforme descrito acima.
3. A configuração no `docker-compose.yml` funciona como está — sem alterações.

#### GPUs de data center (A100, H100, etc.)

Essas GPUs tipicamente não possuem saídas de display. Se você só precisa de
computação (sem GUI do Gazebo):

```yaml
capabilities: [gpu, utility, compute]  # Remover 'graphics' e 'display'
```

Para simulação headless, use:

```bash
roslaunch beetle_omni bringup_nmpc_omni.launch real_machine:=false simulation:=True headless:=True nmpc_mode:=0
```

#### GPUs AMD

Este ambiente é **somente NVIDIA**. Suporte a GPUs AMD exigiria substituir o
NVIDIA container toolkit por [ROCm](https://rocm.docs.amd.com/) e alterações
significativas no Dockerfile. Isso não é suportado atualmente.

---

## Início Rápido

### 1. Clonar o repositório

```bash
git clone --recurse-submodules git@github.com:CarlosCraveiro/beetle-omni-env.git
cd beetle-omni-env
```

Se você já clonou sem `--recurse-submodules`:

```bash
git submodule update --init --recursive
```

### 2. Compilar a imagem Docker

```bash
docker compose build
```

> **Nota:** A primeira compilação demora bastante — instala ROS-O, compila
> acados a partir do fonte, clona repositórios de terceiros via wstool e
> resolve dependências do rosdep. Compilações subsequentes usam o cache de
> camadas do Docker.

### 3. Permitir X11 forwarding (para GUI do Gazebo / RViz)

```bash
xhost +local:docker
```

### 4. Iniciar o container

```bash
docker compose run beetle_omni
```

Você cairá em um shell bash dentro do container em `/root/ros_ws`, com ROS-O
e acados já carregados.

### 5. Primeira compilação catkin

Dentro do container:

```bash
catkin build
```

> **Importante — Apenas na primeira compilação:** Antes do primeiro
> `catkin build`, você precisa descomentar a lista de modelos NMPC em
> `src/jsk_aerial_robot_dev/aerial_robot_control/scripts/nmpc/gen_nmpc_code_all.sh`.
> Isso gera o código do solver acados. Após a compilação ter sucesso,
> comente-os de volta. Veja o
> [Passo 3 no README do robô](ros_ws/src/jsk_aerial_robot_dev/robots/beetle_omni/README.md)
> para detalhes.

---

## Executando a Simulação

### Terminal 1 — Iniciar a simulação

```bash
source devel/setup.bash
roslaunch beetle_omni bringup_nmpc_omni.launch real_machine:=false simulation:=True headless:=False nmpc_mode:=0
```

### Terminal 2 — Controle por teclado

Abra outro terminal no mesmo container:

```bash
docker exec -it beetle_omni_sim bash
```

Dentro:

```bash
source devel/setup.bash
rosrun aerial_robot_base keyboard_command.py
```

- Pressione `r` para armar os motores
- Pressione `t` para decolar

### Terminal 3 — Enviar trajetória (após hover)

Quando o terminal principal imprimir **"Hovering"**:

```bash
docker exec -it beetle_omni_sim bash
source devel/setup.bash
rosrun aerial_robot_planning mpc_smach_node.py beetle1
```

Escolha a trajetória desejada no menu.

---

## Gerenciamento do Submódulo

O código-fonte em `ros_ws/src/jsk_aerial_robot_dev` é um submódulo git
apontando para
[AnnaVrg/jsk_aerial_robot_dev](https://github.com/AnnaVrg/jsk_aerial_robot_dev)
no branch `develop/MPC_tilt_mt`.

### Atualizar para o commit mais recente

```bash
cd ros_ws/src/jsk_aerial_robot_dev
git pull origin develop/MPC_tilt_mt
cd ../../..
git add ros_ws/src/jsk_aerial_robot_dev
git commit -m "Update jsk_aerial_robot_dev submodule"
```

### Inicializar submódulos aninhados

O repositório `jsk_aerial_robot_dev` possui um submódulo (`gazebo_model`) que
requer acesso SSH a `ut-dragon-lab/gazebo_model`. Se você tem acesso:

```bash
cd ros_ws/src/jsk_aerial_robot_dev
git submodule update --init --recursive
```

---

## Detalhes Técnicos

| Componente | Detalhes |
|---|---|
| **Imagem base** | `ubuntu:22.04` |
| **Distribuição ROS** | ROS-O (one) — `ros-one-desktop-full` |
| **acados** | v0.5.0 com solvers QPOASES + OSQP |
| **Localização acados** | `/opt/acados` (dentro do container) |
| **t_renderer** | Baixado automaticamente ou compilado do fonte (tera_renderer v0.0.35) |
| **Interface Python** | Instalada via `pip install -e /opt/acados/interfaces/acados_template` |
| **rosinstall** | `aerial_robot_debian.rosinstall` (mais completo) |
| **NumPy** | Fixado em `<= 1.26.4` para compatibilidade com casadi |
| **Catkin skiplist** | `ublox_gps`, `ublox`, `ublox_msgs`, `ublox_serialization` (somente hardware) |

### Variáveis de ambiente (definidas pelo entrypoint)

```bash
ACADOS_SOURCE_DIR=/opt/acados
LD_LIBRARY_PATH=/opt/acados/lib:$LD_LIBRARY_PATH
```

---

## Resolução de Problemas

### X11 forwarding não funciona (sem GUI)

```bash
# No host, permitir que o Docker se conecte ao X11
xhost +local:docker

# Verificar se DISPLAY está definido
echo $DISPLAY   # Deve ser :0 ou :1
```

Se estiver usando Wayland, pode ser necessário `xwayland` ou definir
`GDK_BACKEND=x11`.

### GPU não detectada dentro do container

```bash
# Testar acesso à GPU
docker run --rm --gpus all nvidia/cuda:12.0.0-base-ubuntu22.04 nvidia-smi

# Se falhar, certifique-se de que nvidia-container-toolkit está instalado e reinicie o Docker
sudo nvidia-ctk runtime configure --runtime=docker
sudo systemctl restart docker
```

### catkin build falha com erros de jobserver

Este é um problema intermitente conhecido com compilações paralelas. Basta
executar `catkin build` novamente.

### Conflitos de versão do NumPy

ROS-O e casadi requerem versões específicas do NumPy. O Dockerfile fixa
`numpy <= 1.26.4`. Se encontrar erros de versão dentro do container:

```bash
pip3 install "numpy<=1.26.4"
```

### Limpando o cache de compilação

Para uma compilação catkin limpa do zero:

```bash
# No host
docker compose down -v    # Remove os named volumes (build, devel, logs)
docker compose run beetle_omni
# Dentro do container
catkin build
```

---

## Licença

Este projeto está licenciado sob a [Licença MIT](LICENSE).

O submódulo
[jsk_aerial_robot_dev](https://github.com/AnnaVrg/jsk_aerial_robot_dev) possui
sua própria licença — consulte o repositório correspondente.
