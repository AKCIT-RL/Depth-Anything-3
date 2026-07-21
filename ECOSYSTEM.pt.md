# Depth Anything V3 — Mapa do Ecossistema

> Data da pesquisa: 20/05/2026. Projetos, issues e benchmarks refletem o estado de cada repositório nessa data.

---

## Índice

1. [O que é o ComfyUI?](#o-que-é-o-comfyui)
2. [Nodes ComfyUI para o DA3](#nodes-comfyui-para-o-da3)
3. [Integrações ROS2](#integrações-ros2)
4. [Addon para Blender](#addon-para-blender)
5. [Visualizadores de Vídeo e Ferramentas de Streaming](#visualizadores-de-vídeo-e-ferramentas-de-streaming)
6. [Outros Projetos Notáveis](#outros-projetos-notáveis)
7. [Recomendações por Tarefa](#recomendações-por-tarefa)
8. [Referência Rápida de Deploy](#referência-rápida-de-deploy)

---

## O que é o ComfyUI?

**ComfyUI** é uma interface baseada em grafos de nós para executar pipelines de IA generativa localmente — principalmente Stable Diffusion e seus sucessores (SDXL, Flux, Wan). Em vez de uma interface com abas e botões (como o Automatic1111), o ComfyUI expõe todo o pipeline de geração como um grafo acíclico dirigido (DAG) visual: cada nó é uma operação (carregar modelo, amostrar latentes, decodificar imagem, estimar profundidade), e as arestas são os fluxos de dados entre eles. Essa arquitetura é inspirada no compositor do Blender ou nos Blueprints do Unreal Engine.

**Por que é relevante no espaço de IA generativa:**

- **Re-execução seletiva**: Reprocessa apenas os nós cujas entradas mudaram — 10–20% mais rápido que o Automatic1111 em trabalho iterativo.
- **Técnicas avançadas chegam aqui primeiro**: ControlNet, IP-Adapter e AnimateDiff apareceram no ComfyUI antes de outras interfaces.
- **Mais de 1000 pacotes de nós personalizados** disponíveis via [ComfyUI Manager](https://github.com/ltdrdata/ComfyUI-Manager) (mais de 100k instalações; incorporado ao núcleo do ComfyUI no final de 2025).
- **Escala**: 150k usuários ativos mensais, 50k membros no Discord, 88% dos usuários instalam nós personalizados.

**ComfyUI vs Automatic1111:**

| Aspecto | ComfyUI | Automatic1111 |
|---------|---------|---------------|
| Interface | Grafo de nós (DAG visual) | Baseada em formulários (abas e controles) |
| Curva de aprendizado | Íngreme — usuários técnicos | Suave — iniciantes |
| Flexibilidade | Alta — controle total do pipeline | Média — fluxos pré-definidos |
| Velocidade | 10–20% mais rápido | Referência base |
| Maturidade do ecossistema | Crescendo rápido (1000+ nós) | Extensões mais maduras |
| Chegada de funcionalidades avançadas | Primeiro | Segue o ComfyUI |

Para o DA3 especificamente, o ComfyUI é onde a estimação de profundidade é combinada com ControlNet para geração de imagens, com SAM3 para segmentação, e com exportadores de nuvem de pontos para pipelines 3D.

---

## Nodes ComfyUI para o DA3

### 1. ComfyUI-DepthAnythingV3 — Node Principal

**Repo**: [PozzettiAndrea/ComfyUI-DepthAnythingV3](https://github.com/PozzettiAndrea/ComfyUI-DepthAnythingV3)
**Instalação**: ComfyUI Manager → buscar "Depth Anything V3" | ou `git clone` em `custom_nodes/`

A implementação de referência. Expõe toda a superfície de capacidades do DA3:

| Node | Finalidade |
|------|-----------|
| Estimação de Profundidade | Profundidade por imagem única ou múltiplas vistas |
| Atenção Multi-Vista | Consistência entre frames no estilo vídeo |
| DA3 para Nuvem de Pontos | Exporta geometria `.ply` |
| Segmentação de Céu | Mascara o céu antes da normalização de profundidade |
| Estimação de Pose da Câmera | Recupera intrínsecos/extrínsecos |
| Processamento em Tiles | Imagens de alta resolução (>4K) sem estouro de memória |
| Geração de Malha | Relevo 3D a partir da profundidade |

**Modelos suportados** (7 variantes, baixadas automaticamente do HuggingFace):

| Modelo | Parâmetros | Melhor para |
|--------|-----------|------------|
| DA3-Small | 80M | Velocidade |
| DA3-Base | 120M | Equilíbrio |
| DA3-Large | 350M | Qualidade |
| DA3-Giant | 1,15B | Máxima qualidade |
| DA3Mono-Large | 350M | Imagem única monocular |
| DA3Metric-Large | 350M | Profundidade com escala real |
| DA3Nested-Giant-Large | 1,4B | Ensemble métrico + multi-vista |

**VRAM mínima**: Base=4GB+, Large=8GB+

**Issues abertas (12)** — principais:

| # | Problema | Gravidade |
|---|---------|----------|
| #46 | Saída falha ao exibir apesar de geração bem-sucedida | Alta |
| #45 | Instalador danificou o ComfyUI (removeu sage/flashattention) | Alta |
| #43 | PreStartupScript falha: `No module named 'comfy_env'` | Alta (instalação) |
| #37 | Node multi-vista processa frames de forma independente, não em lote | Média |
| #32 | Incompatibilidade com GPU AMD (ROCm/HIP) | Plataforma |
| #30 | Arquivos `.ply` gerados ilegíveis em visualizadores comuns | Média |
| #51 | Saída em 12/16 bits solicitada | Feature |

**Veredito**: Melhor ponto de entrada completo. 12 issues abertas não é alarmante para um node ativo, mas os erros de `comfy_env` (#43, #45) são uma fricção real na instalação — use o ComfyUI Manager para evitá-los.

---

### 2. ComfyUI-DepthAnythingV3-TBG — Correção de Normalização

**Repo**: [Ltamann/ComfyUI-DepthAnythingV3-TBG](https://github.com/Ltamann/ComfyUI-DepthAnythingV3-TBG)
**Instalação**: Clone em `custom_nodes/`; modelos baixam automaticamente para `ComfyUI/models/depthanything3/`

**O problema que resolve**: A saída bruta do DA3 é linearmente correta, mas normaliza o céu para branco puro. Alimentar isso em um modelo ControlNet de profundidade padrão quebra a geração porque o ControlNet foi treinado com mapas de profundidade no estilo V2. Este fork adiciona um **Node de Saída no Estilo V2** que recorta e reescala o intervalo de profundidade para corresponder ao que o ControlNet espera.

**O que é diferente do node principal:**
- Adiciona o node de saída com normalização no estilo V2 (a correção principal)
- Recorte adequado das regiões de céu em vez de branqueamento
- Integra SAM3 para fluxos de trabalho com segmentação
- Mesmo suporte a 7 modelos do node principal

**Lacunas conhecidas**: Segmentação de céu e condicionamento de câmera disponíveis apenas em variantes específicas (não na Metric-Large).

**Veredito**: Se você usa DA3 com **ControlNet ou qualquer fluxo de difusão**, comece aqui — não pelo node principal. A diferença de normalização não é cosmética; é a diferença entre condicionamento de profundidade correto e quebrado.

---

### 3. ComfyUI-Depth-Anything-Tensorrt — Velocidade

**Repo**: [yuvraj108c/ComfyUI-Depth-Anything-Tensorrt](https://github.com/yuvraj108c/ComfyUI-Depth-Anything-Tensorrt)
**Instalação**: Clone + `pip install -r requirements.txt`; requer GPU NVIDIA

**O que o TensorRT faz**: O framework de otimização de inferência da NVIDIA compila modelos ONNX em motores de execução específicos para o hardware, fundindo operações e aplicando quantização FP16. Resultado: estimação de profundidade **até 14× mais rápida** com perda de qualidade desprezível.

**Nodes expostos:**

| Node | Finalidade |
|------|-----------|
| Depth Anything TensorRT (Básico) | Saída do mapa de profundidade |
| Depth Anything TensorRT Avançado | Valores de profundidade linear bruta |
| Exibição de Mapa de Profundidade | Visualização (colormap, contraste, gama, inversão) |
| Construtor de Motor | Conversão ONNX→TRT dentro do ComfyUI |

**Cobertura de modelos**: V1, V2, V3 (DA3Mono-Large, DA3Metric-Large) e Distill-Any-Depth — todos via pipeline ONNX→TRT.

**Benchmarks:**

| Hardware | FPS | Notas |
|----------|-----|-------|
| H100 (FP16) | 213 | DA3-Small @ 1280×720 |
| RTX 4090 | 24–35 | Modelos V1 |
| RTX 5090 | Testado/funcionando | Plataforma de teste mais recente |

**Issues**: Bem mantido. Dois problemas históricos corrigidos:
- Depreciação do `nvidia-cuda-runtime-cu13` no Python 3.12 → corrigido, use `nvidia-cuda-runtime`
- Motor recarregando continuamente em execuções subsequentes → corrigido no PR #9

**Veredito**: A camada de velocidade padrão para qualquer fluxo de trabalho com GPU NVIDIA. Requer build do motor na primeira execução (~5 min), depois instantâneo. O node Engine Builder do PR #15 torna isso indolor. **Usuários AMD estão excluídos** — não há caminho ROCm.

---

### 4. ComfyUI-Video-Depth-Anything — Consistência Temporal

**Repo**: [yuvraj108c/ComfyUI-Video-Depth-Anything](https://github.com/yuvraj108c/ComfyUI-Video-Depth-Anything)
**Instalação**: Clone + `pip install -r requirements.txt`

Wrapper não oficial do ComfyUI para o [Video Depth Anything (Destaque do CVPR 2025)](https://github.com/DepthAnything/Video-Depth-Anything). Aborda a maior falha de aplicar profundidade por frame em vídeo: **flicker temporal** — onde os valores de profundidade saltam de frame para frame mesmo em cenas estáticas.

**Nodes expostos:**
- `VideoDepthAnythingProcess` — node principal
- Fluxo de trabalho exemplo: `/workflows/video_depth_anything.json`

**Variantes de modelo (6):**

| Modelo | Notas |
|--------|-------|
| `video_depth_anything_vits/b/l.pth` | Profundidade relativa |
| `metric_video_depth_anything_vits/b/l.pth` | Profundidade métrica |

**Restrições conhecidas:**
- Modelos grandes requerem ≥24GB de VRAM — use Small se houver restrição de memória
- FP16 recomendado para memória e velocidade
- Último teste: ComfyUI v0.8.2, RTX 5090, CUDA 13.0

**Veredito**: A ferramenta certa quando a saída é um vídeo (não uma imagem estática). DA3 por frame produz profundidade com flicker que quebra a maioria dos efeitos de vídeo downstream. Este node adiciona a janela temporal que torna o vídeo utilizável.

---

### Guia de Seleção de Node ComfyUI

| Tarefa | Node Recomendado |
|--------|----------------|
| Condicionamento de profundidade ControlNet | **TBG** (correção de normalização) |
| Máxima qualidade em imagem única | **Node principal** (DA3-Giant) |
| Processamento em lote / produção | **TensorRT** |
| Vídeo com consistência temporal | **Video Depth Anything** |
| Exportação de nuvem de pontos / PLY | **Node principal** (DA3_ToPointCloud) |
| Profundidade métrica (robótica, AR) | **Node principal** ou **TBG** com DA3Metric-Large |
| GPU AMD | **Node principal** (única opção; TensorRT excluído) |

---

## Integrações ROS2

### 1. ros2-depth-anything-v3-trt — RWTH Aachen (Produção)

**Repo**: [ika-rwth-aachen/ros2-depth-anything-v3-trt](https://github.com/ika-rwth-aachen/ros2-depth-anything-v3-trt)
**Autor**: Instituto de Engenharia Automotiva, RWTH Aachen University
**Linguagem**: Node ROS2 em C++
**Estrelas**: 459 | **Forks**: 51
**Contato**: opensource@ika.rwth-aachen.de

#### Arquitetura

```
Imagem da Câmera + CameraInfo
        ↓
  Pré-processamento (CPU/GPU)
        ↓
  Inferência TensorRT C++ (GPU)
        ↓
  Pós-processamento:
    - Escalonamento por distância focal: (fx+fy)/2 ÷ 300,0
    - Pixels de céu → profundidade no percentil 99
    - Ampliação cúbica para resolução original
        ↓
  Saída: Imagem de Profundidade Float32 + PointCloud2
```

#### Funcionalidades Principais
- **Saída de profundidade métrica** com escalonamento baseado na distância focal (unidades do mundo real)
- Geração de **PointCloud2** incluída (colorização RGB opcional)
- Modos de precisão FP16 e FP32
- Colormaps, tratamento de céu e saída de depuração configuráveis
- ROS2 Jazzy no Ubuntu 24.04

#### Preparação do Modelo (ponto de fricção importante)
A exportação ONNX requer **patch manual** no modelo oficial da ByteDance:
- Alterar dtype do autocast de `bfloat16` → `float16`
- Garantir que as dimensões de entrada sejam múltiplos de 14
- Saídas: `depth [B, 1, H, W]` + logits de classificação de céu

Imagem Docker pré-construída disponível:
```bash
docker pull tillbeemelmanns/ros2-depth-anything-v3:latest-dev
```

#### Desempenho
| Hardware | FPS |
|----------|-----|
| NVIDIA Quadro RTX 6000 | ~50 FPS |

Nenhum benchmark oficial para Jetson publicado.

#### Issues Abertas
- **#16** (aberta, março de 2026): Compatibilidade JetPack 6.2 / TensorRT 10.3 — indica possível atrito com as versões mais recentes do toolchain da NVIDIA.

#### Requisitos
- CUDA 12.8.1+, TensorRT 10.9 (requisitos rígidos)
- ROS2 Jazzy, Ubuntu 24.04
- Câmera com calibração (tópico CameraInfo obrigatório)
- Docker com runtime NVIDIA

#### Dificuldade de Deploy: **Moderada–Alta**

O passo de preparação do ONNX, a fixação rígida de versões de CUDA/TensorRT e o build C++ com colcon adicionam fricção. A imagem Docker mitiga a maior parte, mas casar a imagem base com o stack de drivers não é trivial.

```bash
# Após preparação do modelo ONNX:
colcon build --packages-select depth_anything_v3 --cmake-args -DCMAKE_BUILD_TYPE=Release
source install/setup.bash
ros2 launch depth_anything_v3 depth_anything_v3.launch.py
```

#### Veredito
O **pacote ROS2 para DA3 mais completo para produção**. Profundidade métrica, PointCloud2, performance em C++, manutenção institucional — a escolha certa se você tem GPUs enterprise e uma equipe de DevOps. O histórico de uma única issue aberta e o respaldo acadêmico sinalizam estabilidade. A issue do JetPack vale monitoramento se você planeja deploy no Jetson.

---

### 2. GerdsenAI Depth Anything 3 ROS2 Wrapper — Foco no Jetson

**Repo**: [GerdsenAI/GerdsenAI-Depth-Anything-3-ROS2-Wrapper](https://github.com/GerdsenAI/GerdsenAI-Depth-Anything-3-ROS2-Wrapper)
**Autor**: GerdsenAI
**Linguagem**: Python ROS2
**Licença**: MIT (wrapper) + dependente do modelo (Apache 2.0 para DA3-Small; CC-BY-NC-4.0 para Base/Large)

#### Arquitetura — Divisão Host-Container

Este projeto resolve um problema real do Jetson: **as ligações Python do TensorRT estão quebradas em ambientes JetPack containerizados**. A solução: executar a inferência TensorRT no host e comunicar com o container ROS2 via memória compartilhada.

```
Sistema Host (JetPack 6.x):
  Motor de Inferência TensorRT (~15ms de inferência)
        ↓ /dev/shm/da3 memória compartilhada (~8ms IPC)
Container Docker:
  Drivers de Câmera ROS2 → Publisher
        ↓
  /depth (Float32) + /depth_colored (BGR8) + /confidence (Float32)
```

#### Funcionalidades Principais
- **Deploy com um comando**: `./run.sh` cuida de tudo
- **Detecção automática de hardware**: seleciona DA3-Small/Base/Large com base na VRAM disponível
- **Múltiplas distribuições**: Humble, Jazzy, Iron
- **Agnóstico à câmera**: assina qualquer tópico `/image_raw`
- Tempo de reinicialização após o primeiro build: ~10 segundos

#### Desempenho (Jetson Orin NX 16GB)
| Modo | FPS | Inferência |
|------|-----|-----------|
| TensorRT FP16 | 43+ FPS | ~23ms |
| Tempo real com câmera | 23+ FPS | — |
| PyTorch FP32 (comparação) | ~5 FPS | ~153ms |

Memória: ~1,2GB (Nano), ~2,5GB (Orin AGX)

#### Issues Abertas
Nenhuma issue aberta — mas o projeto solicita explicitamente cobertura de testes nos caminhos de produção SharedMemory/TensorRT. Deployments reais confirmados no RTX 5060, Jetson Nano Orin e Orin NX.

**Geração de nuvem de pontos ainda não implementada** — uma lacuna significativa em relação à RWTH.

#### Requisitos
- JetPack 6.x (para Jetson) ou CUDA 12.1+ x86
- TensorRT 10.3+ no host
- Docker com runtime NVIDIA
- cuDNN 9.x

#### Dificuldade de Deploy: **Baixa–Moderada**

```bash
git clone https://github.com/GerdsenAI/GerdsenAI-Depth-Anything-3-ROS2-Wrapper.git
cd GerdsenAI-Depth-Anything-3-ROS2-Wrapper
./run.sh
# Primeira execução: 15–20 min (build Docker + compilação do motor TRT)
# Execuções seguintes: ~10 seg
```

#### Veredito
O **caminho mais rápido para o DA3 em um robô Jetson**. A abstração `./run.sh` esconde toda a complexidade do TensorRT/Docker. Zero issues abertas é um sinal amarelo (muito novo para ter acumulado issues), mas os relatos de adoção da comunidade são positivos. Falta: escalonamento de profundidade métrica e saída de nuvem de pontos. Se precisar disso, use RWTH ou adicione um node de pós-processamento.

---

### Comparação dos Projetos ROS2

| | RWTH Aachen | GerdsenAI |
|---|---|---|
| Linguagem | C++ | Python |
| Hardware alvo | GPUs enterprise (RTX 6000) | Jetson (Orin NX/AGX) |
| Desempenho | ~50 FPS (RTX 6000) | 43+ FPS (Orin NX FP16) |
| Profundidade métrica | Sim (escalonada por distância focal) | Não (apenas relativa) |
| PointCloud2 | Sim | Ainda não implementado |
| Deploy | Moderado–Alto | Baixo–Moderado |
| Distribuições ROS2 | Jazzy | Humble, Jazzy, Iron |
| Issues abertas | 1 (compat. TRT/JetPack) | 0 (lacunas de cobertura) |
| Sinal de manutenção | Instituição acadêmica | Startup / comunidade |
| Melhor para | Sistemas RTX de produção | Prototipagem com Jetson |

---

## Addon para Blender

**Repo**: [xy-gao/DA3-blender](https://github.com/xy-gao/DA3-blender)
**Instalação**: Baixar ZIP → Blender > Editar > Preferências > Add-ons > Instalar do Disco

Um addon para Blender que usa o DA3 para reconstruir geometria 3D diretamente dentro do Blender a partir de uma ou múltiplas imagens.

**O que faz:**
- Entrada: pasta de imagens (foto única ou sequência de imagens)
- Executa inferência do DA3 para gerar mapas de profundidade
- Gera **geometry nodes de nuvem de pontos** com materiais dentro do Blender
- **Detecção de movimento**: identifica objetos em movimento entre frames e os anima separadamente como geometria distinta
- **Filtro de Bordas**: remoção opcional de pixels ao redor de transições abruptas de profundidade (reduz ruído nas bordas dos objetos)
- Resolução configurável em múltiplos de 14 (padrão 504×504)

**Casos de uso:**
- Reconstrução 3D de foto única para arte conceitual ou layout de cena
- Efeitos de paralaxe animados a partir de sequências de imagens
- Matte/recorte baseado em profundidade para compositing
- Geometria base para escultura ou retopologia

**Limitações conhecidas:**
- A saída é uma nuvem de pontos, não uma malha — requer etapas adicionais (reconstrução de Poisson, remesh) para superfícies limpas
- Granularidade de resolução limitada a múltiplos de 14 (restrição arquitetural do DA3)
- Sem prévia em tempo real — a inferência executa por solicitação

**Dificuldade de deploy: Fácil** — instalação padrão de addon do Blender; o modelo DA3 é baixado automaticamente.

---

## Visualizadores de Vídeo e Ferramentas de Streaming

### 1. VideoDepthViewer3D — Streaming WebXR em Tempo Real

**Repo**: [amariichi/VideoDepthViewer3D](https://github.com/amariichi/VideoDepthViewer3D)

Um backend Python + frontend Three.js/WebXR que recebe um vídeo MP4, executa o DA3Metric-Large em cada frame em tempo real e transmite a malha de profundidade para um navegador via WebSocket.

**Modos de visualização:**
- **Normal (PC 2D/3D)**: malha de profundidade Three.js no navegador
- **Estéreo SBS (0DOF)**: estéreo lado a lado para displays 3D passivos
- **VR (RawXR)**: renderização WebXR para headsets de VR (experimental)

**Stack tecnológica**: Python (inferência DA3METRIC-LARGE) → WebSocket → Three.js/WebXR

**Dificuldade de deploy: Média–Alta** — requer executar um servidor Python local, um navegador com suporte a WebXR e GPU suficiente para inferência em tempo real com DA3Metric-Large.

**Veredito**: Mais interessante para prototipagem de VR/display 3D. O modo VR é explicitamente experimental, mas representa um caso de uso único no ecossistema — profundidade ao vivo para VR a partir de vídeo.

---

### 2. Video Depth Anything — Consistência Temporal (CVPR 2025)

**Repo**: [DepthAnything/Video-Depth-Anything](https://github.com/DepthAnything/Video-Depth-Anything)
**Artigo**: Destaque do CVPR 2025
**HuggingFace Space**: [depth-anything/Video-Depth-Anything](https://huggingface.co/spaces/depth-anything/Video-Depth-Anything)

O sucessor acadêmico ao DA3 por frame para vídeo. Aborda o problema fundamental de que profundidade de imagem única aplicada frame a frame produz mapas de profundidade instáveis mesmo em cenas estáticas.

**Como funciona:**
- Mantém um cache de estado oculto entre frames
- Modo streaming: processa um frame por vez, carrega o contexto temporal adiante
- Lida com vídeos arbitrariamente longos sem degradação de qualidade

**Variantes de modelo**: ViT-S/B/L, variantes métricas para cada tamanho

**Dificuldade de deploy: Fácil** — demo web no HuggingFace não requer configuração; instalação local segue o padrão do DA2.

**Veredito**: A resposta canônica para "como obter profundidade consistente em vídeo?". O wrapper ComfyUI (Seção 4 acima) empacota isso para uso em pipeline. Se o seu projeto produz mapas de profundidade em vídeo, este é o modelo a usar — não o DA3 por frame.

---

### 3. Demo Gradio Oficial do DA3

**Repo**: [ByteDance-Seed/Depth-Anything-3](https://github.com/ByteDance-Seed/depth-anything-3) (integrado)
**HuggingFace Space**: [depth-anything/depth-anything-3](https://huggingface.co/spaces/depth-anything/depth-anything-3)

A forma mais rápida de testar o DA3 — sem instalação necessária no HuggingFace. Para uso local:

```bash
da3 gradio --model-dir <caminho> --workspace-dir <caminho> --gallery-dir <caminho>
```

Inclui visualização em galeria, ferramentas de comparação e suporte a entrada multi-vista.

**Dificuldade de deploy: Trivial** (web) / **Fácil** (CLI local).

---

## Outros Projetos Notáveis

### awesome-depth-anything-3 — Wrapper Python

**Repo**: [Aedelon/awesome-depth-anything-3](https://github.com/Aedelon/awesome-depth-anything-3)
**PyPI**: `pip install awesome-depth-anything-3`

Uma camada de API simplificada sobre o repo oficial da ByteDance. Fornece profundidade métrica, geração de nuvem de pontos, estimação de pose da câmera e geração de 3DGS a partir de imagens únicas em poucas linhas de Python. Bom ponto de entrada para projetos que não precisam de ComfyUI ou ROS.

---

### Integração DA3 com DeepStream

**Repo**: [Raessan/depth_anything_v3_deepstream](https://github.com/Raessan/depth_anything_v3_deepstream)

Integração com NVIDIA DeepStream 8.0 — suporta câmeras USB, arquivos de vídeo, imagens e streams RTSP. Direcionado tanto para GPUs desktop quanto para Jetson. Preenche a lacuna entre TensorRT puro e um pipeline de mídia completo.

**Dificuldade de deploy: Alta** — requer instalação do SDK NVIDIA DeepStream.

---

### Visualização com Rerun

**Repo**: [rerun-io/prompt-da](https://github.com/rerun-io/prompt-da)

Demo do PromptDepthAnything com visualização 3D baseada no Rerun para profundidade métrica em 4K, nuvens de pontos e reconstrução 3D. Usa Pixi para gerenciamento de ambiente.

```bash
pixi run app
```

Bom para exploração de dados e depuração da qualidade de saída de profundidade antes de integrar em um pipeline.

---

## Recomendações por Tarefa

| Tarefa | Melhor Ferramenta | Por quê |
|--------|------------------|---------|
| ControlNet / geração de imagens | **Node TBG do ComfyUI** | Normalização estilo V2; DA3 bruto quebra fluxos de difusão |
| Máxima qualidade de profundidade (estática) | **Node principal ComfyUI, DA3-Giant** | Maior modelo, 1,15B parâmetros |
| Inferência em lote rápida | **Node TensorRT do ComfyUI** | 14× mais rápido; motor integrado ao grafo |
| Profundidade de vídeo consistente | **Video Depth Anything** | CVPR 2025; cache temporal elimina flicker |
| Nuvem de pontos 3D / exportação PLY | **Node principal ComfyUI** (DA3_ToPointCloud) | Saída PLY direta; importável no Blender/Meshlab |
| 3D a partir de foto no Blender | **Addon DA3-blender** | Integração nativa com Blender; detecção de movimento |
| Visualização de profundidade em VR | **VideoDepthViewer3D** | Única ferramenta com streaming WebXR do DA3 |
| ROS2 em GPU enterprise | **RWTH Aachen (TRT)** | Profundidade métrica + PointCloud2 + performance C++ |
| ROS2 no Jetson | **Wrapper GerdsenAI** | `./run.sh` em um comando; 43+ FPS no Orin NX |
| Teste rápido / sem instalação | **HuggingFace Space** | Zero configuração |
| Pipeline Python com script | **awesome-depth-anything-3** | `pip install`; API limpa |
| Stream RTSP / câmera ao vivo | **Integração DeepStream** | Pipeline de mídia com inferência GPU |

---

## Referência Rápida de Deploy

| Projeto | Complexidade de instalação | Tempo até o primeiro resultado |
|---------|--------------------------|-------------------------------|
| HuggingFace Space (DA3) | Nenhuma | < 1 min |
| awesome-depth-anything-3 | `pip install` | ~5 min |
| Addon DA3-blender | Instalar ZIP | ~5 min |
| Node TBG do ComfyUI | ComfyUI Manager | ~10 min |
| Node TensorRT do ComfyUI | Clone + build do motor | ~15 min |
| Video Depth Anything (local) | `pip install` | ~10 min |
| VideoDepthViewer3D | Servidor local + navegador WebXR | ~20 min |
| Wrapper ROS2 GerdsenAI | `./run.sh` | 15–20 min (primeira execução) |
| ROS2 RWTH Aachen | Prep ONNX + Docker + colcon | 1–2 horas |
| Integração DeepStream | Instalação do SDK DeepStream | 2+ horas |

---

*Fontes: repositórios oficiais, issues do GitHub, discussões no ROS Discourse, documentação do ComfyUI e artigos do CVPR/arXiv citados no texto.*
