# Depth Anything V3 — Guia Rápido do Ecossistema

## 🎨 Para Artistas e Criadores de Conteúdo

### ComfyUI + Nodes do DA3

**O que é o ComfyUI?**
É um programa visual onde você conecta blocos (chamados de "nodes") como peças de Lego para criar pipelines de IA. Cada bloco faz uma coisa: um carrega o modelo, outro estima profundidade, outro gera uma imagem. Você conecta com linhas e vê o resultado. É como o editor de nodes do Blender, mas para IA generativa.

**Por que usar com DA3?**
Você pode combinar o mapa de profundidade do DA3 com outros modelos de IA para:
- Gerar novas imagens que respeitam a geometria da foto original
- Criar efeitos 3D e paralaxe em vídeo
- Exportar nuvens de pontos para o Blender

---

### Qual node ComfyUI usar?

#### ✅ Node Principal — para começar
**[ComfyUI-DepthAnythingV3](https://github.com/PozzettiAndrea/ComfyUI-DepthAnythingV3)**
- **O que faz**: Estima profundidade, exporta nuvem de pontos (.ply), detecta céu, estima pose da câmera
- **Como instalar**: ComfyUI Manager → buscar "Depth Anything V3" → Instalar
- **Quando usar**: Quando você quer explorar o DA3 pela primeira vez ou exportar 3D
- ⚠️ **Problema conhecido**: A normalização do céu pode quebrar fluxos com ControlNet — veja o TBG abaixo

#### ✅ Node TBG — para usar com ControlNet
**[ComfyUI-DepthAnythingV3-TBG](https://github.com/Ltamann/ComfyUI-DepthAnythingV3-TBG)**
- **O que faz**: Tudo do node principal + corrige como o mapa de profundidade é normalizado
- **Quando usar**: Sempre que for usar o mapa de profundidade para guiar geração de imagens (ControlNet)
- **Por que importa**: O DA3 trata o céu como "infinitamente branco". O ControlNet não entende isso e quebra. Este node corrige o problema.
- 💡 **Regra simples**: Vai usar com Stable Diffusion ou Flux? Use TBG.

#### ⚡ Node TensorRT — para quem tem GPU NVIDIA e quer velocidade
**[ComfyUI-Depth-Anything-Tensorrt](https://github.com/yuvraj108c/ComfyUI-Depth-Anything-Tensorrt)**
- **O que faz**: Executa o DA3 até 14× mais rápido otimizando para o hardware da NVIDIA
- **Quando usar**: Quando velocidade é prioridade (produção, batch, tempo real)
- **Requisito**: GPU NVIDIA obrigatório — não funciona com AMD
- 💡 **Primeira vez**: Demora ~5 min para compilar o motor. Depois é instantâneo.

#### 🎬 Node de Vídeo — para quem trabalha com vídeo
**[ComfyUI-Video-Depth-Anything](https://github.com/yuvraj108c/ComfyUI-Video-Depth-Anything)**
- **O que faz**: Estima profundidade em vídeos sem o efeito de "tremido" entre frames
- **Quando usar**: Quando você precisa de profundidade consistente ao longo do tempo em um vídeo
- **Por que importa**: Aplicar DA3 frame a frame faz a profundidade "piscar". Este node resolve isso.

---

**Resumo visual de qual node usar:**

```
Quero testar o DA3 pela primeira vez
  → Node Principal

Vou usar com ControlNet / gerar imagens
  → TBG

Quero velocidade máxima com GPU NVIDIA
  → TensorRT

Minha entrada é um vídeo
  → Node de Vídeo
```

---

## 🤖 Para Robótica e Automação

### Dois projetos ROS2 prontos para usar

ROS2 é o sistema operacional usado em robôs. Os projetos abaixo fazem o DA3 rodar dentro do ROS2, recebendo imagens de câmera e publicando mapas de profundidade em tempo real.

---

#### Para robôs com GPU potente (datacenter / workstation)
**[ros2-depth-anything-v3-trt — RWTH Aachen](https://github.com/ika-rwth-aachen/ros2-depth-anything-v3-trt)**

| | |
|--|--|
| Quem fez | Universidade RWTH Aachen (Alemanha) — instituto de engenharia automotiva |
| O que entrega | Mapa de profundidade em metros reais + Nuvem de pontos 3D |
| Velocidade | ~50 FPS em RTX 6000 |
| Nível de dificuldade | ⬛⬛⬛⬜⬜ Moderado–Alto |
| Melhor para | Sistemas de produção com GPU potente |

**Como funciona em 3 passos:**
1. Câmera publica imagem no ROS2
2. O node processa com TensorRT e escala pela distância focal da câmera
3. Publica: profundidade em metros + nuvem de pontos colorida

**Ponto de atenção**: Requer exportar o modelo manualmente para ONNX (com um patch no código original). Versão Docker disponível, mas precisa casar com sua versão de CUDA/TensorRT.

**Falta**: Benchmark oficial no Jetson (um issue aberto sobre isso).

---

#### Para robôs com Jetson (borda / embarcado)
**[GerdsenAI Depth Anything 3 ROS2 Wrapper](https://github.com/GerdsenAI/GerdsenAI-Depth-Anything-3-ROS2-Wrapper)**

| | |
|--|--|
| Quem fez | GerdsenAI |
| O que entrega | Mapa de profundidade relativa + colorização |
| Velocidade | 43+ FPS no Jetson Orin NX (TensorRT FP16) |
| Nível de dificuldade | ⬛⬛⬜⬜⬜ Baixo–Moderado |
| Melhor para | Jetson (Orin NX, AGX) — prototipagem rápida |

**Como funciona:**
```bash
git clone <repo>
./run.sh   # isso é tudo — o script cuida do Docker, TensorRT e tudo mais
```

**Por que é especial**: Resolve um problema sutil — o TensorRT do Jetson não funciona dentro de containers Docker. A solução é rodar a inferência fora do container e comunicar via memória compartilhada. É uma arquitetura engenhosa.

**O que falta**: Não calcula distância em metros (apenas profundidade relativa) e ainda não gera nuvem de pontos.

---

**Quando usar cada um:**

| Situação | Escolha |
|---------|---------|
| Tenho RTX / GPU enterprise, preciso de profundidade em metros | **RWTH Aachen** |
| Tenho Jetson e quero rodar rápido | **GerdsenAI** |
| Preciso de nuvem de pontos no ROS2 | **RWTH Aachen** (único que tem) |
| Quero subir em 15 minutos | **GerdsenAI** (`./run.sh`) |

---

## 🧊 Para quem trabalha com Blender

### [DA3-blender](https://github.com/xy-gao/DA3-blender)

Um addon simples que você instala no Blender e que usa o DA3 para transformar fotos em geometria 3D diretamente dentro do programa.

**Como funciona:**
1. Você aponta para uma pasta de imagens
2. O addon roda o DA3 em cada imagem
3. Aparece uma nuvem de pontos com material no viewport do Blender

**Funcionalidades especiais:**
- Se você passar uma sequência de imagens (como frames de vídeo), ele detecta objetos que se moveram entre frames e os anima separadamente
- Opção de suavizar bordas ruidosas nos limites dos objetos

**Limitação**: A saída é uma nuvem de pontos, não uma malha sólida. Para usar em render ou animação você vai precisar de uma etapa extra (Poisson Mesh no Blender ou equivalente).

**Instalação**: Baixar ZIP do GitHub → Blender > Editar > Preferências > Add-ons > Instalar do Disco. O modelo baixa automaticamente.

---

## 🎬 Para visualizar profundidade em vídeo

### [VideoDepthViewer3D](https://github.com/amariichi/VideoDepthViewer3D)

Você passa um vídeo MP4, e ele gera a profundidade em tempo real e mostra no navegador como uma malha 3D. Tem até modo VR (experimental) para headsets WebXR.

**Modos:**
- PC normal: vê a malha de profundidade no browser
- Estéreo: duas telas lado a lado para displays 3D passivos
- VR: para headsets com suporte a WebXR

**Requisito**: GPU boa o suficiente para rodar DA3Metric-Large em tempo real.

---

### [Video Depth Anything](https://github.com/DepthAnything/Video-Depth-Anything) — CVPR 2025

O modelo científico oficial para vídeo. Não é um visualizador — é um modelo treinado especificamente para manter profundidade coerente ao longo do tempo.

**Por que existe**: Se você rodar o DA3 normal em cada frame do vídeo, a profundidade "pisca" — cada frame dá um resultado levemente diferente. Este modelo usa memória entre frames para manter consistência.

**Como testar agora**: [HuggingFace Space](https://huggingface.co/spaces/depth-anything/Video-Depth-Anything) — sem instalação.


## 🚀 Qual usar para cada situação — resumo final

| O que você quer fazer | Ferramenta |
|----------------------|-----------|
| Testar o DA3 agora, sem instalar nada | [HuggingFace Space](https://huggingface.co/spaces/depth-anything/depth-anything-3) |
| Usar com Stable Diffusion / Flux / ControlNet | ComfyUI + Node TBG |
| Exportar nuvem de pontos (.ply) para Blender | ComfyUI + Node Principal |
| Reconstrução 3D direto no Blender a partir de foto | Addon DA3-blender |
| Vídeo com profundidade consistente (sem piscar) | Video Depth Anything |
| Ver vídeo em 3D / VR no browser | VideoDepthViewer3D |
| Robô com Jetson, resultado rápido | GerdsenAI ROS2 Wrapper |
| Robô com GPU potente, precisão em metros | RWTH Aachen ROS2 |
| Usar DA3 em script Python simples | `pip install awesome-depth-anything-3` |
| Stream de câmera ao vivo / RTSP | DA3 DeepStream |

## ⏱️ Quanto tempo leva para começar?

| Ferramenta | Tempo para primeiro resultado |
|-----------|------------------------------|
| HuggingFace Space | Menos de 1 minuto |
| Addon Blender | ~5 minutos |
| Video Depth Anything (web) | ~1 minuto |
| ComfyUI + TBG | ~10 minutos |
| ComfyUI + TensorRT | ~20 minutos (compila motor na 1ª vez) |
| GerdsenAI ROS2 | 15–20 minutos (1ª vez) |
| RWTH Aachen ROS2 | 1–2 horas |