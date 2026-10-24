# Fixture 来源与旧数据迁移

现成数值 fixture 来自规范目录的 `quantizer_vectors.json` 和 `walkthrough_vectors.json`，参考模型测试直接读取原件，不复制一份易失去同步的 golden。`scripts/gen_quant_vectors.py` 先核对 17 条手写 PoT 向量，再生成 signed32 边界笛卡尔积、63 个合法指数、两种输出格式及由 seed 决定的随机样本。期望值使用 Python `Fraction` 精确有理数和 ties-to-even，避免 float 丢精度。

生成的 `quant_vectors.mem` 每行依次为十六进制：`acc32 bias32 exp7 int4 q8 saturated meta82`。`exp7` 是二补码，`q8` 包含 Q4 符号扩展；独立 JSON receipt 记录 seed、数量、SHA256。生成产物写入 `out/`，无需提交大文件。

旧 `alg/src/8_input_tokens.txt` 与 weight 文本属于 legacy 数据，未默认接入 v2：

1. 声明源矩阵的 M/N/K、数值位宽和行列顺序。旧 weight 按列存储时先转为 `W[k][n]`。
2. A 必须在指定 ACT4/6/8/10/12 范围内，W 必须在 W4/W8 范围内。超范围的旧 12bit weight 应显式选择保留 in-range 子集或重新量化；禁止静默截位。
3. bias 采用累加器整数单位，指数满足 -31…31，QPARAM reserved 清零。
4. 用 dense oracle 重新生成输出与 sparse-event oracle 交叉校验；原始文件、转换策略和 SHA256 一并记录。
5. 再按 `02_PROTOCOLS.md` 的固定 P/C/SEG_MAX stride 编码 ACT_BG、ACT_SIGN、WEIGHT、QPARAM。m/n_base 仅影响输出坐标。

整机 UVM `v2_image_builder` 已提供合规的图像构建样例，包括未用 token/K/channel 填入非零毒值和 INT4 高 nibble 随机化，方便验证屏蔽与符号解释。
