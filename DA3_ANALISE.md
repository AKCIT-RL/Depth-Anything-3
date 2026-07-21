# 🧠 Depth Anything 3 — Análise Técnica do Paper + Estado da Comunidade

> **Fonte:** [arXiv 2511.10647](https://arxiv.org/abs/2511.10647) · ByteDance Seed · Nov 2025  
> **Issues:** [github.com/ByteDance-Seed/Depth-Anything-3/issues](https://github.com/ByteDance-Seed/Depth-Anything-3/issues)

---

## O Que Foi Feito de Revolucionário

O DA3 quebra um paradigma da visão 3D: em vez de treinar modelos especializados separados para estimativa de profundidade monocular, estimativa de pose de câmera, reconstrução multi-view e síntese de novas vistas, **um único transformer simples** (backbone DINOv2 sem modificações arquiteturais) unifica todas essas tarefas.

As duas apostas centrais, validadas experimentalmente:

> *"Um conjunto mínimo de alvos de predição é suficiente — não é necessário aprendizado multi-tarefa complexo. Um único transformer simples basta como backbone."*

<!-- 📸 IMAGEM: Fig. 1 do paper — visão geral (Opera House, inputs → point cloud) -->

---

## Arquitetura

O modelo é composto por três blocos encadeados:

**1. Entrada adaptativa**
Cada imagem é recortada em patches e convertida em tokens — o formato padrão de um Vision Transformer. Se as poses das câmeras forem conhecidas, cada visão recebe um token extra codificando o campo de visão, a rotação e a posição da câmera via uma pequena rede MLP. Se as poses não forem conhecidas, todas as visões compartilham um mesmo token aprendível genérico que age como placeholder. Dessa forma a mesma arquitetura funciona com e sem calibração.

**2. Transformer único (DINOv2 sem modificações)**
O backbone alterna entre dois tipos de atenção:
- Nos primeiros dois terços das camadas: cada imagem "conversa consigo mesma" — atenção dentro de cada visão, como num modelo monocular comum.
- No terço final das camadas: os tokens de todas as visões são embaralhados juntos e o transformer processa tudo de uma vez — atenção cruzada entre visões. Não existe nenhuma módulo especial para isso; basta reorganizar a ordem dos tokens antes de entrar na camada.

Essa proporção 2:1 (intra-visão : cross-view) mostrou empiricamente o melhor equilíbrio entre qualidade e eficiência.

**3. Dual-DPT Head + Camera Head**
A saída do transformer alimenta uma cabeça DPT compartilhada que "remonta" as features de diferentes escalas. A partir dessas features processadas, duas branches paralelas geram as predições finais: uma para o mapa de profundidade e outra para o ray map. As branches compartilham os módulos de remontagem e divergem apenas na última etapa de fusão, forçando-as a aprender representações compatíveis.

Uma terceira cabeça minúscula opera sobre um único token por visão para estimar FOV, rotação e translação da câmera — seu custo computacional é inferior a 0.1% do total.

<!-- 📸 IMAGEM: Fig. 2 do paper — diagrama do pipeline completo -->

**Ponto-chave do Dual-DPT:** As duas branches (depth e ray) compartilham os módulos de reassemble e diferem apenas nas camadas de fusão finais. Isso força forte interação entre as tarefas evitando representações redundantes.

<!-- 📸 IMAGEM: Fig. 3 do paper — diagrama do Dual-DPT Head -->

**Cross-view sem modificação do transformer:** A atenção cross-view é implementada simplesmente reorganizando os tokens de entrada — nenhuma mudança arquitetural no ViT. Com uma única imagem, o modelo automaticamente reduz a estimativa monocular.

---

## Como Estimam as Coisas

### Representação Depth-Ray (inovação central)

Prever uma matriz de rotação 3D diretamente é notoriamente difícil porque ela precisa obedecer a restrições matemáticas rígidas (ser ortogonal, determinante 1). O DA3 contorna isso completamente: em vez de prever a rotação, o modelo prediz **para cada pixel da imagem um raio no espaço 3D**.

Cada raio é descrito por dois vetores de três números: onde ele começa (o centro óptico da câmera naquele frame) e para onde ele aponta (a direção no espaço do mundo). Para obter o ponto 3D correspondente a um pixel, basta pegar o valor de profundidade daquele pixel e "caminhar" essa distância ao longo do raio — multiplicação simples, sem matrizes de rotação.

A grande vantagem é que os raios nunca precisam ser normalizados; sua magnitude carrega a escala da cena, então profundidade e geometria ficam naturalmente consistentes entre frames.

### Recuperação de Parâmetros de Câmera

Dado que o modelo prediz o ray map completo, recuperar a matriz intrínseca (focal length, centro óptico) e a pose da câmera é um problema de otimização clássico:

1. **Centro da câmera** — é simplesmente a média de todas as origens dos raios preditos para aquele frame. Como todos os raios partem do mesmo ponto (o centro óptico), a média converge para ele.

2. **Intrínsecas e rotação** — o modelo imagina uma câmera "identidade" hipotética cujos raios apontam diretamente para os pixels. Existe uma transformação linear (homografia) que mapeia esses raios ideais para os raios reais preditos. Encontrar essa transformação é um problema de mínimos quadrados resolvido pelo algoritmo DLT — uma sequência de operações matriciais que tem solução fechada em fração de segundo. A matriz resultante é então decomposta matematicamente em duas partes: uma que representa as intrínsecas (forma triangular superior) e outra que representa a rotação (ortogonal), recuperando os parâmetros da câmera sem nenhuma otimização iterativa.

### Paradigma Teacher-Student

O problema central do treinamento é que dados reais (LiDAR, COLMAP) têm depth esparso, ruidoso e inconsistente — supervisioná-los diretamente piora o modelo.

A solução é um processo em dois estágios:

1. **Professor treinado só em sintéticos** — como dados sintéticos têm depth perfeito e denso, o professor aprende a gerar mapas de profundidade de altíssima qualidade. Ele nunca vê dados reais.

2. **Alinhamento por RANSAC** — o depth relativo do professor (sem escala absoluta) é alinhado com as medições reais esparsas (que têm escala, mas são ruidosas) encontrando o melhor fator de escala e deslocamento que minimiza o erro nos pontos válidos. O RANSAC ignora automaticamente os pontos ruidosos do sensor.

3. **Aluno (DA3) aprende dos dois** — supervisionado pelas pseudo-labels densas e nítidas do professor, complementadas pela escala absoluta correta vinda dos sensores reais. O melhor dos dois mundos: densidade e nitidez do sintético, escala métrica do real.

<!-- 📸 IMAGEM: Fig. 4 do paper — exemplos de datasets reais de baixa qualidade -->

### Losses de Treinamento

O treinamento otimiza cinco sinais simultaneamente, cada um cobrindo um aspecto diferente da geometria:

- **Erro de profundidade por pixel** — compara o valor de profundidade predito com o ground-truth pixel a pixel, ponderado pela confiança estimada do modelo. Pixels onde o modelo está inseguro contribuem menos para a loss.

- **Erro no ray map** — compara os raios preditos com os raios ideais derivados da câmera real. Garante que a geometria angular (orientação dos raios) esteja correta.

- **Erro no point map 3D** — reprojeita os pixels preditos para o espaço 3D e compara com os pontos reais. É o sinal mais direto de consistência geométrica global — se a profundidade e os raios estão certos, os pontos 3D devem bater.

- **Erro de pose da câmera** — compara o FOV, a rotação (quaternion) e a translação estimados com os valores reais. Supervisão direta na cabeça de câmera.

- **Erro de gradiente de profundidade** — penaliza diferenças entre os gradientes horizontais e verticais da profundidade predita e real. Isso preserva bordas nítidas (onde a profundidade muda abruptamente) e suavidade em superfícies planas, evitando o efeito "borrado" comum em estimativas de profundidade.

---

## Resultados em Números

| Tarefa | DA3 | Anterior SOTA | Melhoria |
|--------|-----|---------------|----------|
| Pose accuracy AUC@3 (média) | — | VGGT | **+35.7%** |
| Acurácia geométrica F1 (média) | — | Pi3 | **+23.6%** |
| Profundidade monocular δ₁ | **95.3** | DA2: 90.3 | +5 pts |
| NVS PSNR (DL3DV) | **21.33** | VGGT: 20.96 | +0.37 dB |
| Velocidade (A100, Giant) | **37.6 FPS** | VGGT: 34.1 FPS | — |
| Velocidade (A100, Small) | **160.5 FPS** | — | — |

<!-- 📸 IMAGEM: Tabela 2 do paper — comparação pose accuracy em todos os datasets -->

<!-- 📸 IMAGEM: Tabela 3 do paper — comparação reconstruction accuracy -->

**DA3-Large (0.36B params)** supera VGGT (1.19B params) em 5 de 10 settings — 3× menor e mais rápido.

<!-- 📸 IMAGEM: Fig. 5 do paper — trajetórias de câmera comparadas (VGGT vs Pi3 vs Ours vs GT) -->

<!-- 📸 IMAGEM: Fig. 6 do paper — comparação visual de point clouds -->

<!-- 📸 IMAGEM: Fig. 7 do paper — comparação visual de depth maps -->

---

## Contexto Histórico

```
DUSt3R  (2024) → fundou o paradigma feed-forward depth+pose (2 views)
VGGT    (2025) → multi-stage transformer, estado da arte anterior
Pi3     (2025) → permutation-equivariant, unordered images
DA3  (Nov 2025) → single plain transformer, depth+ray, teacher-student
                  +35.7% pose · +23.6% geometria · arquitetura 3× mais simples
```

---

## Pontos Fortes

- **Minimalismo que funciona** — Um único ViT sem engenharia específica bate arquiteturas multi-stage complexas
- **Flexibilidade total de entrada** — 1 a ~1000 imagens, com ou sem poses, qualquer resolução
- **Herda pré-treinamento em escala** — Usa DINOv2 sem modificações; aproveita todo o conhecimento pré-treinado
- **Feed-forward puro** — Sem otimização por cena (sem NeRF-style), um único forward pass
- **Escalabilidade real** — DA3-Small processa 4000+ imagens em uma A100 80 GB
- **Só dados públicos** — Reprodutível, sem datasets proprietários
- **3DGS como extensão natural** — Adicionar uma GS-DPT head converte o backbone em NVS state-of-the-art

---

## Pontos Fracos

**Reconhecidos no próprio paper (Seção 8 — Conclusion):**
- Não lida com **cenas dinâmicas** (objetos em movimento)
- Não integra pistas de linguagem ou interação
- Custo de treino ainda elevado (128×H100 por ~10 dias para o Giant)

**Confirmados pelas issues da comunidade:**
- Qualidade cai em **ambientes de baixa luminosidade** → [#219](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/219)
- Precisão reduzida em **distâncias curtas (<2m)** → [#5](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/5)
- Artefatos em reconstrução com **pessoas/objetos se movendo** → [#173](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/173)
- **Variante Metric-Large incompleta** — `da3metric-large` não suporta inferência condicionada em pose → [#188](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/188), [#147](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/147)
- **3DGS inconsistente** — resultados de Gaussian Splatting frequentemente piores que o point cloud da mesma entrada → [#100](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/100), [#212](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/212)
- **Não determinístico** em certas condições → [#175](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/175)

---

## Issues Mais Reclamadas no GitHub

> 160+ issues abertas em: [github.com/ByteDance-Seed/Depth-Anything-3/issues](https://github.com/ByteDance-Seed/Depth-Anything-3/issues)

### 🔴 Críticas — Afetam Funcionalidade Core

| # | Problema | Link |
|---|----------|------|
| 1 | Gaussians não alinhadas com depth métrico; `align_to_input_ext_scale=True` quebra com 2 views | [#241](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/241), [#242](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/242) |
| 2 | Discrepância entre paper e código no ordering dos canais do ray map | [#218](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/218) |
| 3 | `NameError: reference_view_strategy` — bug em produção | [#250](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/250) |
| 4 | CUDA OOM com 1000+ imagens | [#99](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/99) |
| 5 | Múltiplas sombras e desalinhamento no DA3-Streaming indoor wide-angle | [#254](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/254) |

### 🟡 Qualidade e Usabilidade

| # | Problema | Link |
|---|----------|------|
| 6 | Artefatos em grid nos depth maps | [#92](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/92) |
| 7 | Point clouds incompletos — regiões da cena ausentes | [#208](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/208) |
| 8 | Focal length estimado correlaciona com aspect ratio — suspeito | [#51](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/51) |
| 9 | Inconsistência de resultados com batch sizes grandes | [#133](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/133) |
| 10 | Depth métrico incorreto em road 3D model | [#94](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/94) |

### 🔵 Documentação Ausente

| # | Problema | Link |
|---|----------|------|
| 11 | Código de treinamento não disponível | [#251](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/251) |
| 12 | Scripts de avaliação não publicados (NYUv2, KITTI) | [#109](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/109) |
| 13 | Protocolo de avaliação KITTI AbsRel não documentado | [#252](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/252) |
| 14 | Como usar extrinsics de câmera corretamente | [#192](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/192) |

### 🟢 Feature Requests Mais Populares

| # | Request | Link |
|---|---------|------|
| 15 | Suporte a export ONNX | [#141](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/141) |
| 16 | Pipeline Hugging Face Transformers | [#182](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/182) |
| 17 | Suporte Jetson / dispositivos embarcados | [#96](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/96), [#134](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/134) |
| 18 | Wrapper ROS2 | [#20](https://github.com/ByteDance-Seed/Depth-Anything-3/issues/20) |

---

## Oportunidades de Melhoria

| Gap | Impacto | Dificuldade |
|-----|---------|-------------|
| Cenas dinâmicas (objetos em movimento) | 🔴 Alto | 🔴 Alta |
| Regiões transparentes e reflexivas | 🟡 Médio | 🟡 Média |
| Export ONNX / TensorRT | 🔴 Alto (produção) | 🟡 Média |
| API mais intuitiva + exemplos end-to-end | 🔴 Alto (onboarding) | 🟢 Baixa |
| Streaming com chunk size automático por VRAM | 🟡 Médio | 🟢 Baixa |
| Código de treinamento público | 🔴 Alto (reprodutibilidade) | 🟢 Baixa (decisão) |
| Suporte a distâncias muito curtas (<1m) | 🟡 Médio | 🟡 Média |

---

<!-- 📸 IMAGEM: Fig. 9 do paper — visualizações in-the-wild (Great Wall, Statue of Liberty, Colosseum) -->

<!-- 📸 IMAGEM: Fig. 11 do paper — comparação qualitativa NVS (MVSplat vs DepthSplat vs Fast3R vs VGGT vs DA3) -->

---

> **TL;DR:** DA3 prova que um único transformer pré-treinado + representação depth-ray + distilação teacher-student supera arquiteturas multi-stage especializadas para geometria visual. O código de produção ainda tem gaps (Metric-Large incompleto, 3DGS inconsistente, sem código de treino público), mas como backbone para downstream 3D tasks é o estado da arte atual — e o mais simples da categoria.
