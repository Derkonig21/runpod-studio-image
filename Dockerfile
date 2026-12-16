# Image Runpod pour rendre des vidéos sur GPU : Remotion (Node + Chrome GPU), Blender LTS (Cycles/OptiX), ComfyUI, FFmpeg.
# Tout est installé DANS l'image : le pod démarre sans rien installer. Le volume réseau (/workspace) ne garde que
# les modèles, les caches de téléchargement et les sorties. Aucun secret ici.
#
# Base : image officielle Runpod, CUDA 12.8.1 + PyTorch 2.9.1, Ubuntu 24.04. Elle est déjà en cache sur les machines
# Runpod (démarrage mesuré en 7 à 9 s le 13/12/2026), donc un pod ne télécharge que les couches ajoutées ici.
# CUDA 12.8 demande un pilote NVIDIA ≥ 570 ; les pilotes plus récents (CUDA 13.x) restent compatibles.
FROM runpod/pytorch:1.0.3-cu1281-torch291-ubuntu2404

ARG NODE_VER=v24.14.0
ARG BLENDER_VER=5.2.5
ARG COMFY_REF=v0.48.0
ARG GGUF_REF=6ea2651e7df66d7585f6ffee804b20e92fb38b8a
ARG FFMPEG_URL=https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-n8.1-latest-linux64-gpl-8.1.tar.xz

# Le pilote NVIDIA monte aussi ses bibliothèques graphiques (EGL, Vulkan) : nécessaire au rendu GPU de Chrome.
ENV NVIDIA_DRIVER_CAPABILITIES=all \
    DEBIAN_FRONTEND=noninteractive \
    npm_config_cache=/workspace/cache/npm \
    PIP_CACHE_DIR=/workspace/cache/pip \
    HF_HOME=/workspace/cache/hf

# 1. Bibliothèques système : Chrome (doc Remotion « Linux dependencies »), rendu GPU (Vulkan, EGL), Blender headless, outils.
RUN apt-get update && apt-get install -y --no-install-recommends \
      libnss3 libdbus-1-3 libatk1.0-0 libasound2t64 libxrandr2 libxkbcommon-dev libxfixes3 libxcomposite1 libxdamage1 \
      libgbm-dev libcups2 libcairo2 libpango-1.0-0 libatk-bridge2.0-0 fonts-liberation fonts-noto-color-emoji \
      libvulkan1 vulkan-tools libegl1 libgl1 libgles2 libglvnd0 \
      libxi6 libxxf86vm1 libxrender1 libsm6 libice6 libxkbcommon0 libxkbcommon-x11-0 \
      xz-utils rsync bc git curl ca-certificates \
 && rm -rf /var/lib/apt/lists/*

# 2. Node (même version que le Mac de Cédric), FFmpeg statique, Blender LTS
RUN mkdir -p /opt/node /opt/ffmpeg /opt/blender \
 && curl -sSfL "https://nodejs.org/dist/${NODE_VER}/node-${NODE_VER}-linux-x64.tar.xz" | tar --no-same-owner -xJ -C /opt/node --strip-components=1 \
 && curl -sSfL "${FFMPEG_URL}" | tar --no-same-owner -xJ -C /opt/ffmpeg --strip-components=1 \
 && curl -sSfL "https://download.blender.org/release/Blender${BLENDER_VER%.*}/blender-${BLENDER_VER}-linux-x64.tar.xz" | tar --no-same-owner -xJ -C /opt/blender --strip-components=1 \
 && ln -s /opt/node/bin/node /opt/node/bin/npm /opt/node/bin/npx /opt/ffmpeg/bin/ffmpeg /opt/ffmpeg/bin/ffprobe /opt/blender/blender /usr/local/bin/ \
 && node -v && ffmpeg -version | head -1 && blender --version | head -1

# 3. ComfyUI + ComfyUI-Manager, venv propre qui réutilise le PyTorch CUDA de l'image.
#    Manager v4 = paquet pip (comfyui_manager, version fixée par manager_requirements.txt de ComfyUI), activé au lancement
#    par --enable-manager. Le cloner dans custom_nodes/ (méthode v3) donnait « IMPORT FAILED » (corrigé le 16/12/2026).
#    PyTorch est verrouillé sur celui de l'image (CUDA 12.8) : sans ça, pip tire torch 2.15 en CUDA 13 (+4 Go) pour torchvision.
RUN git clone --depth 1 --branch "${COMFY_REF}" https://github.com/comfyanonymous/ComfyUI.git /opt/ComfyUI \
 && python3 -m venv --system-site-packages /opt/ComfyUI/venv \
 && TV="$(/opt/ComfyUI/venv/bin/python -c 'import torch; print(torch.__version__)')" \
 && echo "torch==${TV}" > /tmp/contraintes.txt \
 && /opt/ComfyUI/venv/bin/pip install --no-cache-dir -c /tmp/contraintes.txt --extra-index-url https://download.pytorch.org/whl/cu128 \
      -r /opt/ComfyUI/requirements.txt -r /opt/ComfyUI/manager_requirements.txt huggingface_hub \
 && /opt/ComfyUI/venv/bin/python -c "import torch, torchvision; print('torch', torch.__version__, 'cuda', torch.version.cuda, 'torchvision', torchvision.__version__); assert torch.version.cuda.startswith('12.'), 'CUDA doit rester en 12.x'" \
 && cd /opt/ComfyUI && venv/bin/python -c "import comfyui_manager, importlib.metadata as m; assert comfyui_manager.__file__.endswith('__init__.py'); print('comfyui_manager', m.version('comfyui_manager'))"
# 4. ComfyUI-GGUF (city96, Apache-2.0), figé sur un commit : charge les modèles quantifiés GGUF (LTX-2.3 Q5 sur 24 Go).
RUN git init -q /opt/ComfyUI/custom_nodes/ComfyUI-GGUF && cd /opt/ComfyUI/custom_nodes/ComfyUI-GGUF \
 && git fetch -q --depth 1 https://github.com/city96/ComfyUI-GGUF.git "${GGUF_REF}" && git checkout -q FETCH_HEAD \
 && /opt/ComfyUI/venv/bin/pip install --no-cache-dir -c /tmp/contraintes.txt -r requirements.txt \
 && /opt/ComfyUI/venv/bin/python -c "import gguf, torch; assert torch.version.cuda.startswith('12.'); print('gguf', gguf.__version__ if hasattr(gguf,'__version__') else 'ok')"
COPY extra_model_paths.yaml /opt/ComfyUI/extra_model_paths.yaml

LABEL org.opencontainers.image.source="https://github.com/Derkonig21/runpod-studio-image" \
      org.opencontainers.image.description="Runpod GPU : Remotion (Chrome GPU), Blender LTS, ComfyUI, FFmpeg" \
      studio.node="${NODE_VER}" studio.blender="${BLENDER_VER}" studio.comfyui="${COMFY_REF}" studio.comfyui_gguf="${GGUF_REF}"
# On garde la commande de démarrage de l'image Runpod (/start.sh : SSH avec PUBLIC_KEY).
