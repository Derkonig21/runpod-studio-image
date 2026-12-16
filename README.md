# runpod-studio-image

Image Docker pour des pods GPU Runpod (testée sur RTX 4090) qui rendent des vidéos :

- **Remotion** : Node 24 et les bibliothèques de Chrome, avec le rendu GPU (Vulkan, EGL) ;
- **Blender 5.2 LTS** : Cycles avec OptiX, en mode headless ;
- **ComfyUI** v0.48.0 et ComfyUI-Manager (paquet pip `comfyui_manager`, à activer avec `--enable-manager` au lancement de `main.py`), dans un venv qui réutilise le PyTorch CUDA de la base ;
- **FFmpeg** 8.1 statique.

Base : `runpod/pytorch:1.0.3-cu1281-torch291-ubuntu2404` (CUDA 12.8.1). Elle est déjà en cache sur les machines Runpod.

Le pod démarre sans rien installer. Le volume réseau monté sur `/workspace` ne garde que :

- `models/` : les modèles ComfyUI ;
- `cache/` : les caches npm, pip et Hugging Face ;
- `outputs/` : les rendus.

## Étiquettes

Chaque build sur `main` publie l'image sous trois étiquettes :

- `ghcr.io/derkonig21/runpod-studio:latest` ;
- `:AAAA-MM-JJ` (date du build) ;
- `:sha-xxxxxxx` (commit).

Pour revenir en arrière, il suffit de pointer sur une étiquette datée.

## Lancer un pod

Le pod se lance avec l'image ci-dessus, la variable `NVIDIA_DRIVER_CAPABILITIES=all` et le volume monté sur `/workspace`.

L'image ne contient aucun secret.
