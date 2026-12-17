按照 **Time MLP + AdaRMSNorm 条件投影离线预计算** 的方案，π0.5 的整个 Diffusion 可以进一步简化，在线计算主要保留你之前测试的 Q、K、V、O、QK、PV、Gate、Up、Down 等算子，以及 Action In/Out 和必要的向量运算。

我按照当前712 KiB方案重新进行了 Tile 级调度模拟，覆盖10个 Denoising Step、180个 Transformer Layer。

先给出最终结果，以 Prefix Length = 1024、预计算结果使用 FP32 保存为例。

| 指标 | 原方案 | 离线预计算方案 |
|---|---:|---:|
| On-chip SRAM | 712 KiB | **712 KiB** |
| Weight Read / Step | 205.031 MiB | **148.531 MiB** |
| KV Read / Step | 4.5 MiB | 4.5 MiB |
| 预计算参数 Read / Step | 0 | 0.430 MiB |
| Total Read / Step | 209.531 MiB | **153.461 MiB** |
| Total Read / 10 Steps | 2095.313 MiB | **1534.609 MiB** |
| DRAM Traffic Reduction | — | **26.76%** |
| 中间激活 DRAM 读写 | 0 | 0 |
| Psum DRAM 读写 | 0 | 0 |
| Weight 每 Step 加载次数 | 1 | 1 |
| KV 每 Step 加载次数 | 1 | 1 |

以上暂不包含量化 Scale、Bias、物理地址对齐等开销，后面单独计算 Scale。

---

# 1. 最终硬件架构

## 1.1 模型与计算参数

| Parameter | Value |
|---|---:|
| Model | π0.5 Action Expert |
| Batch Size | 1 |
| Action Horizon | 50 |
| Action Dimension | 32 |
| Hidden Dimension | 1024 |
| Intermediate Dimension | 4096 |
| Transformer Layers | 18 |
| Diffusion Steps | 10 |
| Query Heads | 8 |
| KV Heads | 1 |
| Head Dimension | 256 |
| Maximum Prefix Length | 1024 |
| PE Array | 10×256 |
| K Tile | 1024 |
| IA / Output | INT8 |
| Weight | INT4 |
| KV Cache | INT4 |
| Psum | INT32 |
| Quantization Scale | Static PoT |
| Precomputed Modulation | FP32 |
| Outlier | 暂不考虑 |

继续采用之前确定的50个 Action Token。预计算参数暂时使用 FP32，以避免引入额外的调制参数量化误差。

## 1.2 SRAM 配置

| SRAM | 简称 | Capacity | 功能 |
|---|---|---:|---|
| Activation SRAM | A-SRAM | 384 KiB | IA、Output、Residual、临时激活 |
| Operand B SRAM 0 | B0 | 128 KiB | Weight / Prefix K |
| Operand B SRAM 1 | B1 | 128 KiB | Weight / Prefix V |
| Partial Sum SRAM | P-SRAM | 64 KiB | INT32 部分和 |
| Scale SRAM | S-SRAM | 8 KiB | PoT Scale |
| **Total** | | **712 KiB** | |

## 1.3 整体架构

```mermaid
flowchart TB
    subgraph DRAM["Off-chip DRAM"]
        W["INT4 Weight"]
        KV["INT4 Prefix KV"]
        S["PoT Quantization Scale"]
        LUT["Precomputed Modulation Table"]
    end

    DMA["DMA Controller"]

    subgraph CHIP["On-chip Accelerator · 712 KiB"]
        subgraph B["Unified Operand B SRAM"]
            B0["Bank 0 · 128 KiB"]
            B1["Bank 1 · 128 KiB"]
        end

        subgraph A["Activation SRAM · 384 KiB"]
            AUX["Auxiliary · 32 KiB"]
            ACT["Activation Workspace · 352 KiB"]
        end

        P["Psum SRAM<br/>64 KiB"]
        SC["Scale SRAM<br/>8 KiB"]

        PE["10 × 256 Sparse GEMM Array"]
        V["Vector Unit"]

        B0 --> PE
        B1 --> PE
        ACT --> PE
        SC --> PE
        PE <--> P
        PE --> V
        AUX --> V
        V --> ACT
        ACT --> V
    end

    W --> DMA
    KV --> DMA
    S --> DMA
    LUT --> DMA

    DMA --> B0
    DMA --> B1
    DMA --> SC
    DMA --> AUX
```

整个架构中有四类需要从 DRAM 加载的数据。

| 数据 | 生命周期 | 更新频率 |
|---|---|---|
| Weight | 整个模型部署周期 | 固定 |
| PoT Scale | 整个模型部署周期 | 固定 |
| Modulation Table | 整个模型部署周期 | 固定时间表下不变 |
| Prefix KV | 一次完整 Inference | 每次新观测重新生成 |

其中 Weight、Scale 和 Modulation Table 都可以在部署前准备好。

---

# 2. 离线预计算阶段

## 2.1 哪些计算可以离线完成？

官方 π0.5 实现中，Time MLP 只依赖 timestep，AdaRMSNorm 内的条件投影只依赖时间向量和静态模型参数。[GitHub](https://github.com/Physical-Intelligence/openpi/blob/main/src/openpi/models/gemma.py?utm_source=chatgpt.com)

因此可以离线执行以下计算。

\[
E_t=\mathrm{SinCosEmbedding}(t)
\]

\[
T_t=\mathrm{SiLU}\left(
\mathrm{SiLU}(E_tW_1+b_1)W_2+b_2
\right)
\]

对于第 \(l\) 层：

\[
[\gamma_{t,l}^{attn},\beta_{t,l}^{attn},g_{t,l}^{attn}]
=T_tW_l^{attn}+b_l^{attn}
\]

\[
[\gamma_{t,l}^{ffn},\beta_{t,l}^{ffn},g_{t,l}^{ffn}]
=T_tW_l^{ffn}+b_l^{ffn}
\]

最终得到每个 timestep、每个 layer、每个子层所需要的调制向量。

```mermaid
flowchart TD
    T["固定10个 Timestep"] --> E["Sin / Cos Embedding"]
    E --> M1["Time MLP In"]
    M1 --> S1["SiLU"]
    S1 --> M2["Time MLP Out"]
    M2 --> S2["SiLU"]

    S2 --> A["18 × Attention Modulation"]
    S2 --> F["18 × FFN Modulation"]
    S2 --> N["Final Norm Modulation"]

    A --> TABLE["Offline Modulation Table"]
    F --> TABLE
    N --> TABLE

    TABLE --> D["Store in DRAM"]
```

这里有一个进一步的优化。

Final AdaRMSNorm 的 Gate 没有被最终输出使用，官方实现只取 Final Norm 返回值中的第一个结果。因此可以仅保存 Final Norm 的 Scale 和 Shift。[GitHub](https://github.com/Physical-Intelligence/openpi/blob/main/src/openpi/models/gemma.py?utm_source=chatgpt.com)

## 2.2 预计算表容量

每个普通 AdaRMSNorm 需要：

\[
3\times1024=3072\text{ Elements}
\]

每个向量采用 FP32。

\[
3072\times4=12\text{ KiB}
\]

Final Norm 需要：

\[
2\times1024\times4=8\text{ KiB}
\]

| 数据 | 数量 | 单次容量 | 每 Step 容量 |
|---|---:|---:|---:|
| Attention Modulation | 18 | 12 KiB | 216 KiB |
| FFN Modulation | 18 | 12 KiB | 216 KiB |
| Final Norm Modulation | 1 | 8 KiB | 8 KiB |
| **Total** | | | **440 KiB** |

完整10步：

\[
440\times10=4400\text{ KiB}
\]

\[
=\boxed{4.297\text{ MiB}}
\]

不同精度下：

| Precision | 每个普通 Norm | 每 Step | 完整10 Steps |
|---|---:|---:|---:|
| FP32 | 12 KiB | 440 KiB | 4.297 MiB |
| FP16 | 6 KiB | 220 KiB | 2.148 MiB |
| INT8 | 3 KiB | 110 KiB | 1.074 MiB |

我建议初始版本使用 FP32。相对于148.5 MiB 的主干 Weight，这440 KiB 的访问开销非常小。

## 2.3 实际部署时的存储结构

可以将预计算表存储为：

```python
attention_modulation[10][18][3][1024]
ffn_modulation[10][18][3][1024]
final_modulation[10][2][1024]
```

运行时根据以下三个参数直接寻址：

```python
step_id
layer_id
sublayer_id
```

不再需要执行 Time MLP 和 Modulation GEMV。

需要注意，离线预计算要求固定模型参数、固定 timestep 序列以及一致的量化和舍入语义。模型或采样时间表改变时应重新生成这张表。

---

# 3. 优化后的完整 Diffusion 执行顺序

离线预计算后，在线计算过程如下。

```mermaid
flowchart TD
    X["Initial Noise<br/>50 × 32"]

    subgraph STEP["Denoising Step × 10"]
        IN["Action In Projection"]

        subgraph LAYER["Transformer Layer × 18"]
            N1["RMSNorm + Scale + Shift"]
            Q["Q Projection"]
            K["K Projection"]
            V["V Projection"]
            R["RoPE"]
            AT["QK → Softmax → PV"]
            O["O Projection"]
            ADD1["Gate × Output + Residual"]

            N2["RMSNorm + Scale + Shift"]
            G["Gate Projection + GELU"]
            U["Up Projection"]
            MUL["Elementwise Multiply"]
            D["Down Projection"]
            ADD2["Gate × Output + Residual"]

            N1 --> Q --> K --> V --> R
            R --> AT --> O --> ADD1
            ADD1 --> N2
            N2 --> G --> U --> MUL --> D --> ADD2
        end

        FN["Final RMSNorm + Scale + Shift"]
        OUT["Action Out Projection"]
        EU["Euler Update"]

        IN --> N1
        ADD2 --> FN --> OUT --> EU
    end

    X --> IN
    EU -->|"Next Step"| IN
    EU --> END["Final Action"]

    T["Offline Modulation Table"] --> N1
    T --> N2
    T --> FN
    KV["Prefix KV"] --> AT
```

对应的计算伪代码为：

```python
x = initial_noise()

for step in range(10):

    h = action_in_proj(x)

    for layer in range(18):

        # Attention modulation
        scale, shift, gate = load_attn_mod(step, layer)

        n = rmsnorm(h)
        n = n * (1 + scale) + shift

        Q = q_proj(n)
        K = k_proj(n)
        V = v_proj(n)

        Q, K = rope(Q, K)

        prefix_K, prefix_V = load_kv(layer)

        attn = attention(
            Q, K, V,
            prefix_K, prefix_V
        )

        h = h + gate * o_proj(attn)

        # FFN modulation
        scale, shift, gate = load_ffn_mod(step, layer)

        n = rmsnorm(h)
        n = n * (1 + scale) + shift

        z = gelu(gate_proj(n)) * up_proj(n)

        h = h + gate * down_proj(z)

    scale, shift = load_final_mod(step)

    h = rmsnorm(h) * (1 + scale) + shift

    velocity = action_out_proj(h)

    x = x + dt * velocity
```

其中 `gate_proj` 和 `up_proj` 在实际硬件中按输出通道分块融合执行。

---

# 4. SRAM 静态地址规划

为了避免动态内存管理，可以将 Activation SRAM 的不同地址在不同计算阶段重复使用。

## 4.1 Auxiliary Region

预留32 KiB。

| 地址范围（KiB） | 容量 | 数据 |
|---|---:|---|
| 0–6.25 | 6.25 KiB | 当前动作 \(x_t\)，FP32 |
| 6.25–12.5 | 6.25 KiB | Velocity，FP32 |
| 12.5–24.5 | 12 KiB | 当前 Modulation |
| 24.5–32 | 7.5 KiB | 向量临时数据、Mask等 |
| **Total** | **32 KiB** | |

Modulation 可以进一步划分为：

| 内容 | 容量 |
|---|---:|
| Scale | 4 KiB |
| Shift | 4 KiB |
| Gate | 4 KiB |

Scale 和 Shift 在完成 Norm 后即可释放，Gate 保留至 Residual Add 完成。

## 4.2 Attention 阶段布局

| A-SRAM 地址（KiB） | 容量 | 内容 |
|---|---:|---|
| 0–32 | 32 | Auxiliary |
| 32–82 | 50 | Hidden State / Residual |
| 82–132 | 50 | Norm Output / Attention Score |
| 132–232 | 100 | Q |
| 232–244.5 | 12.5 | Action K |
| 244.5–257 | 12.5 | Action V |
| 257–357 | 100 | PV Output |
| 357–384 | 27 | Free |

当前 Action K/V 按 INT8 容量保守预留。如果也采用 INT4 紧凑保存，可以再减少12.5 KiB。

## 4.3 FFN 阶段布局

| A-SRAM 地址（KiB） | 容量 | 内容 |
|---|---:|---|
| 0–32 | 32 | Auxiliary |
| 32–82 | 50 | Hidden State / Residual |
| 82–132 | 50 | Norm Output / Down Output |
| 132–332 | 200 | Gate / Fused Intermediate |
| 332–344.5 | 12.5 | Up Tile |
| 344.5–384 | 39.5 | Free |

## 4.4 Operand B SRAM 布局

| 执行阶段 | B0，128 KiB | B1，128 KiB |
|---|---|---|
| Linear | Current Weight | Next Weight |
| Attention | Prefix K | Prefix V |
| FFN Fusion | Gate Weight | Up Weight |
| Down Projection | Current K Tile | Next K Tile |

---

# 5. 统一的 Weight Reuse 调度

保持之前的 Outer-product 数据流。

\[
C_{M\times N}=A_{M\times K}W_{K\times N}
\]

阵列参数：

\[
M_t=10,\quad N_t=256,\quad K_t=1024
\]

执行顺序：

\[
\boxed{N_t\rightarrow K_t\rightarrow M_t\rightarrow K_{\mathrm{inner}}}
\]

```python
for n in range(N_tiles):

    psum = zeros(50, 256)

    for k in range(K_tiles):

        load_weight_tile(k, n)

        for m in range(5):

            for i in range(K_tile_size):

                psum[m] += outer_product(
                    IA[m, k, i],
                    weight_buffer[i, :]
                )

    output[n] = requantize(psum)
```

一个 Weight Tile：

\[
1024\times256\times4\text{ bit}
=128\text{ KiB}
\]

一个跨50个 Token 的完整 Psum：

\[
50\times256\times32\text{ bit}
=50\text{ KiB}
\]

因此一块 Weight 从 DRAM 加载后，可以完成全部5个 M Tile 的计算。

- Spatial Weight Reuse = 10。
- Temporal Weight Reuse = 5。
- 总 Weight Reuse = 50。

对于稀疏跳过，50表示稠密情况下的最大使用机会，实际有效 MAC 次数由稀疏度决定。

---

# 6. Stage 1：Action In Projection

每个 Denoising Step 开始时执行一次。

\[
[50,32]\times[32,1024]
\rightarrow[50,1024]
\]

Weight：

\[
32\times1024\times0.5
=16\text{ KiB}
\]

共4个4 KiB Weight Tile。

| SRAM | 内容 | 占用 |
|---|---|---:|
| A-SRAM | Auxiliary + Hidden State | 82 KiB |
| B0 | Action In Weight Tile | 4 KiB |
| B1 | Next Weight Tile | 4 KiB |
| P-SRAM | 当前 Output Tile | 10 KiB |
| S-SRAM | 对应 Scale | 按粒度 |

### DRAM Traffic

| 数据 | Read | Write |
|---|---:|---:|
| Weight | 16 KiB | 0 |
| IA | 0 | 0 |
| Output | 0 | 0 |

原始动作 \(x_t\) 保存在 Auxiliary 中，供最后 Euler Update 使用。

---

# 7. Stage 2：Attention AdaRMSNorm

从这一阶段开始，进入18层 Transformer 循环。

## 7.1 加载预计算参数

直接从 DRAM 加载：

\[
[\gamma,\beta,g]
\in\mathbb{R}^{3\times1024}
\]

FP32 下为12 KiB。

无需加载原先1.5 MiB 的 Modulation Weight。

## 7.2 执行向量计算

Vector Unit 完成：

\[
N=\frac{X}
{\sqrt{\mathrm{Mean}(X^2)+\epsilon}}
\]

\[
N'=N\odot(1+\gamma)+\beta
\]

随后根据量化策略将结果保存为 INT8。

| SRAM | 内容 | 占用 |
|---|---|---:|
| A-SRAM | Auxiliary，含 Modulation | 32 KiB |
| A-SRAM | Residual | 50 KiB |
| A-SRAM | Norm Output | 50 KiB |
| **A-SRAM Total** | | **132 KiB** |
| B0 | 可预取 Q Weight | ≤128 KiB |
| B1 | 可预取 Q Weight | ≤128 KiB |
| P-SRAM | 无 GEMM Psum | 0 |

### DRAM Traffic

| 数据 | 原方案 | 优化方案 |
|---|---:|---:|
| Modulation Weight | 1536 KiB | 0 |
| Modulation Vector | 0 | 12 KiB |
| **Total** | **1536 KiB** | **12 KiB** |

降低：

\[
1-\frac{12}{1536}
=\boxed{99.22\%}
\]

与此同时，执行 Norm 的时间窗口还可以用于预取 Q Projection Weight。

---

# 8. Stage 3：Q、K、V Projection

三个算子使用相同的 Norm Output。

| Operator | M | K | N | Weight | Output |
|---|---:|---:|---:|---:|---:|
| Q | 50 | 1024 | 2048 | 1024 KiB | 100 KiB |
| K | 50 | 1024 | 256 | 128 KiB | 12.5 KiB |
| V | 50 | 1024 | 256 | 128 KiB | 12.5 KiB |

## 8.1 Operand B 调度

| 时间 | B0 | B1 |
|---|---|---|
| 0 | Compute Q0 | Load Q1 |
| 1 | Load Q2 | Compute Q1 |
| 2 | Compute Q2 | Load Q3 |
| 3 | Load Q4 | Compute Q3 |
| 4 | Compute Q4 | Load Q5 |
| 5 | Load Q6 | Compute Q5 |
| 6 | Compute Q6 | Load Q7 |
| 7 | Load K Weight | Compute Q7 |
| 8 | Compute K Weight | Load V Weight |
| 9 | Load Prefix K | Compute V Weight |
| 10 | Prefix K Ready | Load Prefix V |

## 8.2 Activation SRAM 生命周期

| 阶段 | Aux | Residual | Norm | Q | K | V | Total |
|---|---:|---:|---:|---:|---:|---:|---:|
| Norm | 32 | 50 | 50 | | | | 132 |
| Q | 32 | 50 | 50 | 100 | | | 232 |
| K | 32 | 50 | 50 | 100 | 12.5 | | 244.5 |
| V | 32 | 50 | 50 | 100 | 12.5 | 12.5 | **257** |
| Release Norm | 32 | 50 | | 100 | 12.5 | 12.5 | 207 |

单位为 KiB。

Q、K 完成后进行 RoPE，可原地覆盖。

### DRAM Traffic

\[
1024+128+128
=\boxed{1280\text{ KiB}}
\]

每个 Weight Tile 仅加载一次。

---

# 9. Stage 4：QK、Softmax、PV

这个阶段决定了 KV 是否能够只从 DRAM 读取一次。

## 9.1 加载完整单层 Prefix KV

按照最大 Prefix Length = 1024：

\[
K_{prefix}=[1024,256]
\]

\[
V_{prefix}=[1024,256]
\]

INT4 下：

\[
S_K=S_V=128\text{ KiB}
\]

| SRAM | 内容 | 占用 |
|---|---|---:|
| B0 | Prefix K | 128 KiB |
| B1 | Prefix V | 128 KiB |
| A-SRAM | 当前 Action K/V | 25 KiB（保守） |

此时两个 Operand B Bank 都处于计算使用状态，不能继续用于 Weight Ping-Pong。

## 9.2 Attention 计算调度

\[
S=P+M=1024+50=1074
\]

逐 Head、逐10个 Query Token 计算。

```python
load_prefix_K(B0)
load_prefix_V(B1)

for head in range(8):

    for m in range(5):

        q = Q[head, m]

        scores = compute_qk(
            q, B0, action_K
        )

        prob = softmax(scores)

        output = compute_pv(
            prob, B1, action_V
        )

        PV[head, m] = output
```

共执行：

\[
8\times5=40
\]

组 Attention。

整个过程中两个 Bank 始终保留当前层 KV。

## 9.3 QK 计算

每次计算：

\[
[10,256]\times[256,1074]
\rightarrow[10,1074]
\]

按照256列阵列拆分：

\[
1074=256\times4+50
\]

需要5个输出列块。

其中4块来自 Prefix K，最后一块来自 Action K。

Score 即使采用 FP32：

\[
10\times1074\times4
=41.95\text{ KiB}
\]

可以放到之前释放的50 KiB Norm Output 空间中。

## 9.4 Softmax

直接对10×1074的 Score 逐行执行 Softmax。

可以原地覆盖 Score，并按照 PV 算子的量化策略保存 Probability。

这套方案不强制依赖 Online Softmax。

## 9.5 PV 计算

\[
[10,1074]\times[1074,256]
\rightarrow[10,256]
\]

分别处理 Prefix V 和 Action V，在 P-SRAM 中累加。

\[
S_{\mathrm{psum}}=10\times256\times4
=10\text{ KiB}
\]

## 9.6 SRAM 峰值

| SRAM | 数据 | 占用 |
|---|---|---:|
| A-SRAM | Auxiliary | 32 KiB |
| A-SRAM | Residual | 50 KiB |
| A-SRAM | Q | 100 KiB |
| A-SRAM | Action K/V | 25 KiB |
| A-SRAM | FP32 Score | 41.95 KiB |
| A-SRAM | PV Output | 100 KiB |
| **A-SRAM Total** | | **348.95 KiB** |
| B0 | Prefix K | 128 KiB |
| B1 | Prefix V | 128 KiB |
| P-SRAM | QK/PV Psum | 10 KiB |

剩余 Activation SRAM：

\[
384-348.95=35.05\text{ KiB}
\]

### DRAM Traffic

\[
S_{\mathrm{KV}}=128+128
=\boxed{256\text{ KiB}}
\]

每层 Prefix K/V 只读取一次。

最后一组 QK 完成后，B0 可以预取 O Weight。

最后一组 PV 完成后，B1 可以释放。

---

# 10. Stage 5：O Projection 与 Residual Add

\[
[50,2048]\times[2048,1024]
\rightarrow[50,1024]
\]

因为 K 为2048，因此需要2次 K 分块。

| 参数 | 数值 |
|---|---:|
| N Tiles | 4 |
| K Tiles | 2 |
| Weight Tiles | 8 |
| 每块 Weight | 128 KiB |
| Total Weight | 1024 KiB |

每个 N Tile 的计算过程中：

\[
C_i=A_0W_{0,i}+A_1W_{1,i}
\]

50个 Token 的部分和保存于 P-SRAM。

| SRAM | 内容 | 占用 |
|---|---|---:|
| A-SRAM | Auxiliary | 32 KiB |
| A-SRAM | Residual | 50 KiB |
| A-SRAM | PV Output | 100 KiB |
| A-SRAM | O Output | 50 KiB |
| **A-SRAM Total** | | **232 KiB** |
| B0 | Weight Tile | 128 KiB |
| B1 | Weight Tile | 128 KiB |
| P-SRAM | 50×256 INT32 | 50 KiB |

随后 Vector Unit 执行：

\[
X'=X+g_{\mathrm{attn}}\odot O
\]

直接覆盖 Residual。

完成后释放 PV、O 和 Attention Modulation。

### DRAM Traffic

\[
\boxed{1024\text{ KiB}}
\]

---

# 11. Stage 6：FFN AdaRMSNorm

使用第二组预计算的 Modulation。

\[
[\gamma_{\mathrm{ffn}},\beta_{\mathrm{ffn}},g_{\mathrm{ffn}}]
\]

计算过程与 Attention 前的 AdaRMSNorm 相同，使用不同的调制向量。

| SRAM | 占用 |
|---|---:|
| A-SRAM | 132 KiB |
| B0 | 可预取 Gate Weight |
| B1 | 可预取 Up Weight |
| P-SRAM | 0 |

### DRAM Traffic

\[
\boxed{12\text{ KiB}}
\]

---

# 12. Stage 7：Gate、GELU、Up、Multiply 融合

完整的 FFN Intermediate 为：

\[
[50,4096]
\]

INT8 下占用：

\[
200\text{ KiB}
\]

完整保存 Gate 和 Up 将需要400 KiB，因此必须采用融合。

## 12.1 融合执行顺序

按照256个输出通道进行分块。

\[
N_{\mathrm{tiles}}=\frac{4096}{256}=16
\]

每一块：

\[
G_i=\mathrm{GELU}(XW_{g,i})
\]

\[
U_i=XW_{u,i}
\]

\[
Z_i=G_i\odot U_i
\]

```mermaid
flowchart TD
    X["Norm IA<br/>50 × 1024"]

    X --> G["Gate GEMM"]
    WG["B0 · Gate Weight<br/>128 KiB"] --> G
    G --> A["GELU"]
    A --> Z["Gate / Z Address<br/>50 × 256"]

    X --> U["Up GEMM"]
    WU["B1 · Up Weight<br/>128 KiB"] --> U
    U --> UT["Up Tile<br/>12.5 KiB"]

    Z --> M["Multiply"]
    UT --> M
    M --> F["Overwrite Z<br/>50 × 256"]
```

实际调度：

```python
for n in range(16):

    load_gate_weight(B0, n)

    for m in range(5):
        G = GEMM(IA[m], B0)
        Z[m, n] = GELU(G)

    load_up_weight(B1, n)

    for m in range(5):
        U = GEMM(IA[m], B1)
        Z[m, n] *= U
```

这个循环顺序确保：

- 每个 Gate Weight Tile 加载一次。
- 每个 Up Weight Tile 加载一次。
- 全部50个 Token 复用同一块 Weight。
- 不同时保存完整 Gate 和 Up。

## 12.2 SRAM 占用

| SRAM | 内容 | 占用 |
|---|---|---:|
| A-SRAM | Auxiliary | 32 KiB |
| A-SRAM | Residual | 50 KiB |
| A-SRAM | Norm IA | 50 KiB |
| A-SRAM | Gate / Fused Z | 200 KiB |
| A-SRAM | Up Tile | 12.5 KiB |
| **A-SRAM Total** | | **344.5 KiB** |
| B0 | Gate Weight | 128 KiB |
| B1 | Up Weight | 128 KiB |
| P-SRAM | 当前 Psum | 10 KiB |

剩余：

\[
384-344.5=39.5\text{ KiB}
\]

这里假设 Gate 和 Up 输出可以按照既定量化策略以 INT8 保存。

### DRAM Traffic

\[
S_{\mathrm{Gate}}=1024\times4096\times0.5
=2\text{ MiB}
\]

\[
S_{\mathrm{Up}}=2\text{ MiB}
\]

\[
\boxed{S_{\mathrm{total}}=4\text{ MiB}}
\]

---

# 13. Stage 8：Down Projection 与 Residual Add

这是 K 最大的算子。

\[
[50,4096]\times[4096,1024]
\]

分块情况如下。

| 参数 | 数值 |
|---|---:|
| M Tiles | 5 |
| N Tiles | 4 |
| K Tiles | 4 |
| Weight Tile Count | 16 |
| Output Tile Count | 20 |

对于每个 N Tile，依次加载4个 K Tile。

| 执行阶段 | B0 | B1 | P-SRAM |
|---|---|---|---:|
| K0 | Compute W0 | Load W1 | 50 KiB |
| K1 | Load W2 | Compute W1 | 50 KiB |
| K2 | Compute W2 | Load W3 | 50 KiB |
| K3 | Load Next W0 | Compute W3 | 50 KiB |
| Requantize | Next W0 | 可覆盖 | 释放 |

此时，Norm IA 已经完成最后一次使用，Down Output 可以复用它的地址。

| SRAM | 内容 | 占用 |
|---|---|---:|
| A-SRAM | Auxiliary | 32 KiB |
| A-SRAM | Residual | 50 KiB |
| A-SRAM | FFN Intermediate | 200 KiB |
| A-SRAM | Down Output | 50 KiB |
| **A-SRAM Total** | | **332 KiB** |
| B0 | Current Weight | 128 KiB |
| B1 | Next Weight | 128 KiB |
| P-SRAM | Psum | 50 KiB |

随后执行：

\[
X_{\mathrm{next}}
=X'+g_{\mathrm{ffn}}\odot Y
\]

完成当前 Transformer Layer。

### DRAM Traffic

\[
\boxed{S_{\mathrm{Down}}=2\text{ MiB}}
\]

---

# 14. Stage 9：重复18层

每层结束后，只保留：

\[
H=[50,1024]
\]

以及当前动作和必要的辅助数据。

| SRAM | Layer 结束时状态 |
|---|---|
| A-SRAM | 82 KiB 保留 |
| B0 | 可以预取下一层 Q Weight |
| B1 | 可以预取下一层 Q Weight |
| P-SRAM | 释放 |
| S-SRAM | 更新下一层 Scale |

下一层开始时直接加载下一组 Attention Modulation。

因此不需要为18层分别分配 Activation SRAM。

---

# 15. Stage 10：Final Norm、Action Out、Euler Update

## 15.1 Final AdaRMSNorm

加载预计算的 Scale 和 Shift。

\[
2\times1024\times4=8\text{ KiB}
\]

不再加载1.5 MiB 的 Final Modulation Weight。

## 15.2 Action Out Projection

\[
[50,1024]\times[1024,32]
\]

Weight：

\[
1024\times32\times0.5
=16\text{ KiB}
\]

## 15.3 Euler Update

\[
x_{t+\Delta t}=x_t+\Delta t\cdot v_t
\]

采用 FP32：

| 数据 | Shape | Size |
|---|---|---:|
| Current Action | 50×32 | 6.25 KiB |
| Velocity | 50×32 | 6.25 KiB |
| Total | | 12.5 KiB |

直接在 Auxiliary Region 中完成更新。

下一次 Denoising Step 重新从 Action In Projection 开始。

### DRAM Traffic

| 数据 | Read |
|---|---:|
| Final Modulation | 8 KiB |
| Action Out Weight | 16 KiB |
| Euler Update | 0 |
| **Total** | **24 KiB** |

---

# 16. 整个 Diffusion 的 SRAM 占用汇总

这是当前712 KiB方案的主要容量验证表。

单位均为 KiB。B0/B1 包含可以进行的预取，Scale 按分配容量列出。

| Operator | A-SRAM | B0 | B1 | P-SRAM | S-SRAM |
|---|---:|---:|---:|---:|---:|
| Action In | 82 | 4 | 4 | 10 | ≤8 |
| Attention Norm | 132 | 128 | 128 | 0 | ≤8 |
| Q Proj | 232 | 128 | 128 | 10 | ≤8 |
| K Proj | 244.5 | 128 | 128 | 10 | ≤8 |
| V Proj | 257 | 128 | 128 | 10 | ≤8 |
| RoPE | 207 | 128 | 128 | 0 | ≤8 |
| **QK / Softmax / PV** | **348.95** | 128 | 128 | 10 | ≤8 |
| O Proj | 232 | 128 | 128 | **50** | ≤8 |
| Residual Add | 132 | 可预取 | 可预取 | 0 | ≤8 |
| FFN Norm | 132 | 128 | 128 | 0 | ≤8 |
| **Gate / Up Fusion** | **344.5** | 128 | 128 | 10 | ≤8 |
| Down Proj | 332 | 128 | 128 | **50** | ≤8 |
| Residual Add | 132 | 可预取 | 可预取 | 0 | ≤8 |
| Final Norm | 132 | 16 | — | 0 | ≤8 |
| Action Out | 82 | 16 | — | ≤10 | ≤8 |
| Euler Update | 32 | — | — | 0 | — |
| **Peak** | **348.95** | **128** | **128** | **50** | **待验证** |
| **Capacity** | **384** | **128** | **128** | **64** | **8** |

## 16.1 Activation SRAM 生命周期

```mermaid
xychart-beta
    title "Activation SRAM Occupancy per Operator"
    x-axis ["In","Norm1","Q","K","V","RoPE","Attn","O","Add","Norm2","FFN","Down","Add","Out"]
    y-axis "KiB" 0 --> 400
    bar [82,132,232,244.5,257,207,348.95,232,132,132,344.5,332,132,82]
    line [384,384,384,384,384,384,384,384,384,384,384,384,384,384]
```

## 16.2 各 SRAM 峰值利用率

| SRAM | Capacity | Peak | 剩余 | Peak Utilization |
|---|---:|---:|---:|---:|
| Activation SRAM | 384 | 348.95 | 35.05 | 90.87% |
| B0 | 128 | 128 | 0 | 100% |
| B1 | 128 | 128 | 0 | 100% |
| Psum SRAM | 64 | 50 | 14 | 78.13% |

离线预计算后没有增加 Activation SRAM 的容量需求，因为调制参数始终只需要保存当前子层使用的一组。

---

# 17. DRAM Traffic 详细统计

## 17.1 单个 Transformer Layer

以 \(P=1024\) 为例。

| Operator | Weight | KV | Modulation | Total |
|---|---:|---:|---:|---:|
| Attention Norm | 0 | 0 | 12 | 12 |
| Q Proj | 1024 | 0 | 0 | 1024 |
| K Proj | 128 | 0 | 0 | 128 |
| V Proj | 128 | 0 | 0 | 128 |
| QK | 0 | 128 | 0 | 128 |
| Softmax | 0 | 0 | 0 | 0 |
| PV | 0 | 128 | 0 | 128 |
| O Proj | 1024 | 0 | 0 | 1024 |
| FFN Norm | 0 | 0 | 12 | 12 |
| Gate Proj | 2048 | 0 | 0 | 2048 |
| Up Proj | 2048 | 0 | 0 | 2048 |
| Down Proj | 2048 | 0 | 0 | 2048 |
| Residual / GELU / Mul | 0 | 0 | 0 | 0 |
| **Total（KiB）** | **8448** | **256** | **24** | **8728** |

即：

\[
\boxed{8.5234\text{ MiB / Layer}}
\]

## 17.2 单个 Denoising Step

### Weight

18层主干 Weight：

\[
18\times8448=152064\text{ KiB}
\]

加上 Action In 和 Action Out：

\[
152064+16+16=152096\text{ KiB}
\]

\[
=\boxed{148.53125\text{ MiB}}
\]

### KV Cache

\[
S_{KV}=18\times2\times P\times256\times0.5
\]

\[
=\boxed{4608P\text{ Bytes}}
\]

当 \(P=1024\)：

\[
S_{KV}=4.5\text{ MiB}
\]

### Modulation

\[
S_{\mathrm{mod}}=18\times24+8
=440\text{ KiB}
\]

### 总计

| Data | DRAM Read | DRAM Write |
|---|---:|---:|
| Weight | 148.53125 MiB | 0 |
| Prefix KV | 4.5 MiB | 0 |
| Precomputed Modulation | 0.42969 MiB | 0 |
| Intermediate IA | 0 | 0 |
| Intermediate Output | 0 | 0 |
| Psum | 0 | 0 |
| **Total** | **153.46094 MiB** | **0** |

## 17.3 完整10个 Denoising Step

| Data | DRAM Read | 占比 |
|---|---:|---:|
| Weight | 1485.313 MiB | 96.79% |
| KV Cache | 45 MiB | 2.93% |
| Modulation | 4.297 MiB | 0.28% |
| **Total** | **1534.609 MiB** | **100%** |

```mermaid
pie showData
    title Diffusion DRAM Read Traffic in MiB
    "Weight" : 1485.313
    "KV Cache" : 45
    "Modulation" : 4.297
```

这里统计的是纯 Diffusion 阶段。Prefix KV 在 Prefill 完成后的首次写入、初始输入传输和最终动作输出不包含在内。

---

# 18. 不同 Prefix Length 下的 DRAM Traffic

在线阶段总读取量可以简化为：

\[
\boxed{
S_{\mathrm{step}}
=148.53125
+\frac{4608P}{1024^2}
+0.4296875
}
\]

单位为 MiB。

| Prefix Length | Weight | KV | Modulation | 每 Step | 10 Steps |
|---:|---:|---:|---:|---:|---:|
| 256 | 148.531 | 1.125 | 0.430 | 150.086 | 1500.859 |
| 512 | 148.531 | 2.250 | 0.430 | 151.211 | 1512.109 |
| 640 | 148.531 | 2.813 | 0.430 | 151.773 | 1517.734 |
| 768 | 148.531 | 3.375 | 0.430 | 152.336 | 1523.359 |
| 968 | 148.531 | 4.254 | 0.430 | 153.215 | 1532.148 |
| 1024 | 148.531 | 4.500 | 0.430 | 153.461 | 1534.609 |

可以看到，即使 Prefix Length 从256增加至1024，DRAM Traffic 也仅增加约2.25%。

因此在当前 W4KV4 的架构下，主要的带宽压力仍然来自 Weight。

---

# 19. 考虑 PoT Scale 后的 DRAM Traffic

由于你当前使用离线 Calibration 和 PoT Scale，这部分可以单独统计。

暂时假设：

- Weight Scale = 4 bit。
- KV Scale = 4 bit。
- Group Size = 64。
- Scale 紧凑存储。
- 不考虑 Outlier。
- 采用对称量化，无 Zero Point。

Weight 和 KV 每64个 INT4 数据共享一个4 bit Scale。

因此 Scale 占比：

\[
R_{\mathrm{scale}}
=\frac{4}{64\times4}
=\frac1{64}
=1.5625\%
\]

## 19.1 单个 SRAM Bank 的 Scale

\[
S_{\mathrm{scale,bank}}
=\frac{1024\times256}{64}
\times\frac48
\]

\[
=2\text{ KiB}
\]

| Scale | Capacity |
|---|---:|
| B0 Scale | 2 KiB |
| B1 Scale | 2 KiB |
| IA、Output 及其他 Scale 可用 | 4 KiB |
| Total | 8 KiB |

## 19.2 完整 Traffic

以 \(P=1024\) 为例，按连续紧凑分组估算：

| 数据 | 每 Step | 10 Steps |
|---|---:|---:|
| Weight | 148.531 MiB | 1485.313 MiB |
| Weight Scale | 2.321 MiB | 23.208 MiB |
| KV | 4.500 MiB | 45.000 MiB |
| KV Scale | 0.070 MiB | 0.703 MiB |
| Modulation | 0.430 MiB | 4.297 MiB |
| **Total** | **155.852 MiB** | **1558.521 MiB** |

如果 Scale 采用不同粒度：

| Scale Group Size | Weight + KV Scale / Step | 总读取量 / Step |
|---:|---:|---:|
| 256 | 0.598 MiB | 154.059 MiB |
| 128 | 1.196 MiB | 154.657 MiB |
| 64 | 2.391 MiB | 155.852 MiB |
| 32 | 4.782 MiB | 158.243 MiB |

这些是 Scale 粒度假设下的估算。实际 IA/O Scale 数量、短 K 维的分组 Padding、指数位宽和其他元数据仍需要根据你的量化配置确定。

---

# 20. 在线 GEMM 的计算量是否发生变化？

经过离线预计算后，Time MLP 和 AdaRMSNorm Modulation GEMV 不再在线执行。

实际保留的算子与之前你的主要统计范围已经非常接近。

假设 \(P=1024\)，Action Token = 50。

| Operator | 计算过程 | MAC / Step |
|---|---|---:|
| Action In | 50×32×1024 | 1.638 M |
| Q | 18×50×1024×2048 | 1887.437 M |
| K | 18×50×1024×256 | 235.930 M |
| V | 18×50×1024×256 | 235.930 M |
| QK | 18×8×50×256×1074 | 1979.597 M |
| PV | 18×8×50×1074×256 | 1979.597 M |
| O | 18×50×2048×1024 | 1887.437 M |
| Gate | 18×50×1024×4096 | 3774.874 M |
| Up | 18×50×1024×4096 | 3774.874 M |
| Down | 18×50×4096×1024 | 3774.874 M |
| Action Out | 50×1024×32 | 1.638 M |
| **Total** | | **约19.53 GMAC** |

完整10步：

\[
\boxed{\approx195.3\text{ GMAC}}
\]

按照一次 MAC 对应2 FLOPs 的口径：

\[
\approx390.7\text{ GFLOPs}
\]

这里是稠密等效计算量，尚未代入你的实际稀疏跳过加速比，也未包含 Vector Unit 运算。

---

# 21. 能否保证每个 Step 只读取一次 Weight 和 KV？

我针对当前调度进行了逻辑层面的检查。

每一个 Weight Tile 使用以下唯一标识：

\[
(step,layer,operator,n_{\mathrm{tile}},k_{\mathrm{tile}})
\]

每一个 KV 使用：

\[
(step,layer,K/V)
\]

检查一个完整10步推理过程中是否出现重复加载、未完成复用提前覆盖和 Bank 容量超限。

## 21.1 理论加载次数

| Operator | 每层 Weight Tile 数 |
|---|---:|
| Q | 8 |
| K | 1 |
| V | 1 |
| O | 8 |
| Gate | 16 |
| Up | 16 |
| Down | 16 |
| **Total** | **66** |

完整18层：

\[
66\times18=1188
\]

加上：

- Action In：4次。
- Action Out：1次。
- KV：18×2=36次。

每个 Step：

\[
1188+4+1+36=1229
\]

完整10步：

\[
\boxed{12290\text{ 次 Weight/KV 逻辑块加载}}
\]

不包含 Modulation、Scale 的加载次数，也不代表实际 DRAM Burst 数量。

## 21.2 调度模拟结果

| 检查项 | P=640 | P=968 | P=1024 |
|---|---:|---:|---:|
| Denoising Steps | 10 | 10 | 10 |
| Transformer Layers | 180 | 180 | 180 |
| Weight/KV 加载块数 | 12290 | 12290 | 12290 |
| 重复加载相同 Tile | 0 | 0 | 0 |
| 未完成复用即覆盖 | 0 | 0 | 0 |
| Operand B SRAM Peak | 256 KiB | 256 KiB | 256 KiB |
| Attention A-SRAM 估算峰值 | 333.95 KiB | 346.77 KiB | 348.95 KiB |
| FFN A-SRAM 估算峰值 | 344.5 KiB | 344.5 KiB | 344.5 KiB |
| 调度检查 | 通过 | 通过 | 通过 |

因此，从 Tensor 容量和 Tile 调度角度，当前设计可以实现目标。

实际 RTL 还需要保证以下条件：

1. 每块 Weight 完成全部 M Tile 复用后才能释放。
2. K/V 完成对应全部 Head 和 Query Tile 计算后才能释放。
3. Sparse Scheduler 不破坏上述数据生命周期。
4. Scale 可以随 Weight Tile 一同驻留。
5. K Tile 之间的 Psum 在片内保持有效。
6. DMA 支持 INT4 紧凑布局和 Key 转置访问所需的数据组织。

---

# 22. 初步带宽分析

采用 Scale Group Size = 64，Prefix Length = 1024。

完整10步理论 DRAM 读取量：

\[
1558.521\text{ MiB}\approx1.634\text{ GB}
\]

在不同有效带宽下，纯读取时间下界为：

| Effective DRAM Bandwidth | 单 Step | 10 Steps |
|---:|---:|---:|
| 8 GB/s | 20.43 ms | 204.28 ms |
| 16 GB/s | 10.21 ms | 102.14 ms |
| 32 GB/s | 5.11 ms | 51.07 ms |
| 64 GB/s | 2.55 ms | 25.53 ms |
| 128 GB/s | 1.28 ms | 12.77 ms |
| 256 GB/s | 0.64 ms | 6.38 ms |

这些数值是带宽下界，不是完整 Diffusion Latency。

还需要结合你的 Sparse GEMM 计算周期、Vector Unit、DMA 并行程度和 SRAM 端口竞争确定最终的端到端延迟。

---

# 23. 最终设计总结

我建议将以下配置作为当前硬件的正式建模基线。

| Hardware Parameter | Specification |
|---|---|
| Compute Array | 10×256 Outer-product |
| Data Precision | W4A8 |
| KV Precision | INT4 |
| Quantization | Static PoT |
| Activation SRAM | 384 KiB |
| Unified Weight/KV SRAM | 2×128 KiB |
| Psum SRAM | 64 KiB |
| Scale SRAM | 8 KiB |
| **Total SRAM** | **712 KiB** |
| Weight K Tile | 1024 |
| Maximum Prefix Length | 1024 |
| Action Horizon | 50 |
| Weight Reuse | 跨50个 Token |
| Prefix KV Reuse | 跨8个 Head、5组 Query Tile |
| Time MLP | Offline |
| AdaRMSNorm Modulation | Offline |
| Modulation Table | 4.297 MiB，存放于 DRAM |
| Activation DRAM Spill | 0，按当前调度 |
| Weight Read | 每 Step 每元素一次 |
| Prefix KV Read | 每 Step 每元素一次 |

经过这次优化后，整个 Diffusion 在线数据流可以归纳为四个核心设计：

- **Activation Residency**：利用张量生命周期复用，使中间激活在整个 Diffusion 过程中常驻片内。
- **Weight Reuse**：采用跨 M Tile 的权重复用和 K 分块累加，消除相同 Step 内的权重重复加载。
- **Unified Weight/KV Buffer**：利用 Linear 与 Attention 的执行阶段差异，共享256 KiB Operand B SRAM。
- **Offline Timestep Conditioning**：离线计算时间条件投影，消除低复用率 GEMV，使本次配置下的主要 DRAM Traffic 降低约26.76%。

**这套方案目前已经在容量和逻辑调度层面形成闭环。** 下一步硬件建模最重要的是将实际稀疏计算周期代入上述调度，检查每个 Tile 的 Weight Prefetch、Psum 读写和 Bank 切换是否会成为新的性能瓶颈。