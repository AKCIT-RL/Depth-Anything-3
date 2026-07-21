FROM pytorch/pytorch:2.4.1-cuda12.4-cudnn9-devel

WORKDIR /app

RUN apt-get update && apt-get install -y --no-install-recommends \
    git \
    ninja-build \
    build-essential \
    libgl1-mesa-glx \
    libglib2.0-0 \
    && rm -rf /var/lib/apt/lists/*

COPY . .

# Install xformers --no-deps first so pip install -e . sees it as satisfied
# and does not pull a newer xformers that would upgrade torch.
# xformers is optional in da3 (graceful ImportError fallback in swiglu_ffn.py).
RUN pip install --no-cache-dir --no-deps xformers && \
    pip install --no-cache-dir -e .

# Install gsplat (compiled against CUDA 12.4, sm_86 = RTX 3060)
ENV TORCH_CUDA_ARCH_LIST="8.6"
RUN pip install --no-build-isolation \
    git+https://github.com/nerfstudio-project/gsplat.git@0b4dddf04cb687367602c01196913cde6a743d70

# Install da3_streaming extra dependencies.
# pypose is installed --no-deps to prevent it from downgrading torch.
# faiss-cpu is sufficient for loop-closure database lookups.
RUN pip install --no-cache-dir prettytable numba faiss-cpu && \
    pip install --no-cache-dir --no-deps pypose

# Install OpenUSD for Omniverse USD export (scene_pointcloud.usd, scene_mesh.usd).
RUN pip install --no-cache-dir usd-core

ENTRYPOINT ["da3"]
