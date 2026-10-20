"""Human-reviewed port semantics for baseline eff876e."""
import re

PORTS = {
'clk':'本模块时钟，上升沿采样；顶层实际时钟域见本页接口约定。',
'rst_n':'低有效复位；寄存器通常异步清零，具体例外见本页。',
'clk_1G':'计算/控制域时钟；名称给出设计目标，时序图以周期计。',
'clk_200M':'初始化组包和结果串行读出时钟。',
'rst_n_1G':'计算域外部低有效复位，经 rst_sync 后供核心逻辑使用。',
'rst_n_200M':'200M 域低有效复位，直接供初始化缓冲和 quantizer 使用。',
'ena':'总启动电平；Controller 经过两级同步，低电平使状态机返回 IDLE。',
'config_valid':'串行配置请求电平；经三级移位的第 1/2 位形成上升沿脉冲，每个脉冲接收 1 bit。',
'config_value':'串行配置数据；在 config_valid_shake_pulse 被时钟采样时移入 General_config[0]，36 bit 按高位先发。',
'config_ack':'config_valid_sync[1] 的电平回显；它确认单次配置请求的同步状态。',
'sram_input_en':'16 bit 组包写使能；每个有效上升沿写当前 16 bit 槽位。末槽必须同时有效，详见组包边界。',
'input_SRAM_init_data':'输入初始化数据，16 次传输依次填充 [16*i+:16]，i=0..15。',
'weight_SRAM_init_data':'权重初始化数据，16 次传输依次填充 [16*i+:16]，i=0..15。',
'quantization_out':'quantizer 串行读出状态标志；与 Q_out 的首尾有效关系见本页边界时序，不能直接视为已对齐的数据 valid。',
'Q_out':'14 bit 串行结果字；保持原累加位模式，当前模块没有缩放、舍入或饱和。',
'quantizer_hand_shake':'quantizer 已接收结果的握手；Controller 对其同步并检测上升沿，DAA 延迟一拍后清累加器。',
'quantizer_hand_shake_pulse':'握手同步上升沿，sync[1] & ~sync[2]；送 DAA 清累加器并释放 accumulation_finish。',
'accumulation_finish':'一个 significance 累加结束后置位并保持，等待 quantizer 握手；mode=2 有专门清除分支。',
'last_digit':'当前 significance 为最后一组的电平；与负激活 sign 相与触发最低 BG 的 +1 补偿。',
'compute_en':'累加使能；Controller 为 (ITSB0_compute | ITSB1_compute) & second_round_bubble；在 Digit_ACC 中使能旧 out 累加。',
'MS_Dw':'最高权重 digit 标志；为 1 时 weight[3] 按负权解释，为 0 时 4 bit digit 按无符号解释。',
'input_seg':'输入维度的 16 元素段数，General_config[18:13]。',
'feature_num':'输入维度总数，input_seg << 4，10 bit。',
'processing':'状态为 SC/WC/CS/CW/SS 时为 1。',
'weight_load_st':'状态为 WEIGHT_SRAM_INITIAL 或 SRAM_INITIAL 时为 1，控制权重初始化地址和完成标志。',
'weight_loading_finish':'significance_finish 及延迟/结果握手等待的扩展指示；暂停权重读取及段切换。',
'EDN_e':'当前权重读序列有效项数；weight_load1 时锁存 EDN0，weight_load0 时锁存 EDN1。',
'second_round_bubble':'复位为 0；经历两次准备轮完成后置 1，解除计算屏蔽；名字中的 bubble 为历史命名。',
'Wait1_Exception':'EDN_e==4 且 weight_load0/1 有效时置位；延迟一拍后选择历史 digit/地址。',
'EDN1_Exception':'EDN_e==1 的电平，用于首项选择分支。',
'last_seg_freeze':'输入段计数达到 input_seg-1；结合正在计算的分支冻结另一缓冲/地址队列。',
'MSD_processing':'最高 significance 的符号提取标志；RTL 额外排除最后两个 input segment，精确公式见 Controller。',
'effective_addr':'16 个 4 bit 初始子地址；低位槽为 0，依次至高位槽 15。',
'effective_addr_in':'16 个 4 bit 子地址，通常为 {15,14,...,0}；由四层组合网络按稀疏前缀数压缩。',
'effective_addr_out':'地址 FIFO 最低 4 bit 当前队头；没有独立 valid，必须结合 EDN/poping 使用。',
'Zero_counter_in':'15 个 4 bit 稀疏前缀计数；槽 j 为地址 0..j 的稀疏项数，j=0..14。',
'D_left_most':'第 15 个段内位置是否所有 token 均稀疏，1 表示该项应被剔除。',
'poping':'地址消费/按 EDA 选取 digit 的使能；取沿前队头，沿后 FIFO 移位或 ITSB 输出更新。',
'freezing':'高有效保持；Address_Router 中低于 FIFO 装载优先级，ITSB 中低于 poping_finish 优先级。',
'EDA_FIFO_loading':'高有效 FIFO 并行装载；覆盖冻结/弹出操作。',
'ITSB_load':'高有效锁存本 token 的 16 个 BG 和 16 个 sign；与 poping 同拍时选数读取旧缓冲。',
'poping_finish':'高有效清除 ITSB 的 digit 和 sign 输出，优先于 freezing 和 poping。',
'ITS_from_SRAM':'输入 BG tile；token i、段内 k 的原始 BG 位于 [(i*16+k)*2+:2]；单 token ITSB 使用 [k*2+:2]。',
'sign_input':'本 token 的 16 个完整激活符号；sign_input[k] 对应 ITS_from_SRAM[k*2+:2]。',
'EDA':'4 bit 段内有效位置 k，范围 0..15；poping 沿采样。',
'ED_to_DAA':'ITSB 寄存输出的原始 2bit BG；取反在后续 ED_mux 完成。',
'sign_output':'与所选 digit 配套的完整激活符号；ED_mux 中复制为 16 份。',
'first_load':'Engine 中 ITSB0_load | ITSB1_load 的一拍延迟；控制切换首项历史/当前值选择。',
'ITSB_output_select':'0 选 ITSB0，1 选 ITSB1；还需结合异常控制选择当前或历史输出。',
'ITS_load_select':'直接接 weight_branch_select；ED_mux 中 0 选 ITSB0、1 选 ITSB1，同时参与另一分支的冻结。',
'ED_output':'经原激活符号选择原 BG 或逐位取反 BG，再寄存并复制 16 份；每份 2bit，尚未 +1。',
'p_digits_to_DAA':'8 token × 2bit × 16 副本；副本 j/token i 为 [j*16+i*2+:2]，数值 0..3。',
'p_sign_to_DAA':'8 token × 16 副本；副本 j/token i 为 [j*8+i]，为原激活的符号。',
'p_ITSs':'8×16×2bit 原始 BG tile，token i/k 对应 [(i*16+k)*2+:2]。',
'p_sign':'组合符号总线；token i/k 位于 [i*16+k]。load 及其后一拍有效：MSD 时取原 BG 高位，否则读两片 EDA SRAM；其余时间为 0。',
'input_digit':'2bit 已取反/直通 BG；signbit=1 且 last_digit=1 时内部形成 3bit 的 digit+1。',
'signbit':'完整激活的符号；DAA 中 signbit[i] 对应 token i，Digit_ACC 中用于补偿与结果取负。',
'weight':'4bit 权重 digit；声明 signed，实际部分积解释由 MS_Dw 决定。',
'weight_row':'16 个 4bit 权重 digit，列 j 为 [j*4+:4]，每列共享给 8 个 token。',
'output_row':'8×16 个 14bit 累加结果；token i/列 j 为 [(i*16+j)*14+:14]。总线声明 unsigned，槽内保留补码位模式。',
'acc_out':'14bit signed 累加寄存器；握手清零优先于 compute_en；溢出按 14bit 截断。',
'SRAM_init':'输入初始化阶段使能；weight_init_buffer 的同名端口在顶层连接 Weight_SRAM_init。',
'Weight_SRAM_init':'Controller 处于权重初始化状态时为 1。',
'sram_init_finish':'初始化完成；Controller 在 mode=1 时取输入完成，其余 mode 取输入完成 AND 权重完成。',
'input_SRAM_init_finish':'输入最后一组 BG/最后一段写入后的完成标志；离开输入初始化状态后清零。',
'sram_input_valid':'输入组包计数沿前为 15 时寄存置 1；未额外检查该拍 sram_input_en。',
'input_SRAM_wr_data':'256bit 输入组包；供写控制器在同步 valid 上升沿采样。',
'input_SRAM_wr_data_sync':'1G 域锁存的 256bit 输入数据，采样条件为同步 valid 上升沿；无新脉冲时保持。',
'input_SRAM_wr_en':'输入 SRAM 写使能，内部单拍写请求展宽为 3 个 1G 周期。',
'input_counter_update':'写请求的两拍延迟；与三拍写使能的最后一个周期重叠，供 Controller 更新地址。',
'input_addr_counter':'初始化输入 SRAM 地址，Significance_counter * input_seg + Input_seg_counter。',
'input_SRAM_en':'ITSB0_SRAM_en | ITSB1_SRAM_en，驱动输入 SRAM 读取。',
'input_token_addr':'处理阶段输入 SRAM 读地址；每次 ITS_accumulate_finish 递增，到 significance 数×input_seg 回卷。',
'weight_SRAM_wr_data':'256bit 权重组包；低 128bit/高 128bit 写一组两片 SRAM。',
'weight_SRAM_wr_data_sync':'任一 bank valid 同步上升沿时锁存的 256bit 权重写数据；其余周期保持。',
'weight_branch_select':'weight_load1 时置 0；weight_load0 时置 1；选择权重地址分支，并接 Engine.ITS_load_select。',
'Weight_wr_addr':'权重写地址；bank3 的写请求移位寄存器最低位为 1 时递增/末地址回卷。',
'weight_init_finish':'到 feature_num-1 且 bank3 写请求生效时置 1；weight_load_st 为 0 时清零。',
'Weight_SRAM_rd_en':'寄存权重读使能；processing 内由新段请求、有效个数和结束扩展信号控制。',
'Weight_addr':'10bit 权重读地址，{6bit segment,4bit 有效子地址}；首项/等待例外选择历史地址。',
'output_from_DAA':'2048 个 14bit PE 槽位；握手时整条 28672bit 总线并行锁存。',
'out_valid':'计算域结果就绪电平；quantizer 内仅打一拍后与 ready 相与，结果总线应保持至握手。',
'hand_shake_d1':'hand_shake 的寄存输出；与 quantization_register 装载发生在同一接收沿。',
'rst_n_x':'低有效同步释放复位；外部复位拉低立即变 0，释放后的第 3 个 clk 上升沿变 1。',
'wr_en':'高有效写使能；与 rd_en 同时为 1 时选择写地址并执行写操作。',
'wr_addr':'写字地址，wr_en=1 时送 SRAM A。',
'wr_data':'同步写入的数据；在写时钟沿前满足宏的建立保持要求。',
'rd_en':'高有效读请求；仅 wr_en=0 时选择读地址。',
'rd_addr':'读字地址，在 rd_en=1 且 wr_en=0 时送 SRAM A。',
'Q':'SRAM 读数据，读沿后经过宏 CLK→Q 延迟有效；写入/禁用行为和封装门控见本页。',
'BIST':'0 为正常端口 A/D/CEB/WEB；1 选择 AM/DM/CEBM/WEBM 测试端口。',
'CLK':'SRAM 宏采样时钟，正常模式在有效上升沿进行读/写。',
'CEB':'正常模式低有效片选；1 禁用存储访问。',
'WEB':'正常模式低有效写使能；CEB=0 时，0 写、1 读。',
'A':'正常模式字地址，随有效 CLK 上升沿采样。',
'D':'正常模式写数据；在 CEB=0、WEB=0 的有效上升沿写入。',
'CEBM':'BIST 模式低有效片选。',
'WEBM':'BIST 模式低有效写使能。',
'AM':'BIST 模式字地址。',
'DM':'BIST 模式写数据。',
'RTSEL':'宏读时序调节端口；三个封装都固定接 2\'b00，其他设置按工艺宏说明。',
'WTSEL':'宏写时序调节端口；三个封装都固定接 2\'b00，其他设置按工艺宏说明。',
'a':'乘法器无符号操作数 A；无使能，每个上升沿采样。',
'b':'乘法器无符号操作数 B；无使能，每个上升沿采样。',
'o':'寄存的无符号全精度乘积，宽度为两操作数位宽之和。',
'cin':'半加器第二个 1bit 输入，组合逻辑。',
'sum':'半加器和：a XOR cin。',
'co':'半加器进位：a AND cin。',
'D_reg':'监视信号：16bit 跨 token 稀疏掩码，1 表示所有 8 token 的该位置均可按当前逻辑跳过。',
'Significance_counter':'监视信号：从最高 BG 开始的 significance 序号，3bit。',
'Input_seg_counter':'监视信号：当前 16 元素输入段序号，6bit。',
}


def port_description(m,p):
    n=p['name']; ident=m['id']
    if ident=='Controller' and n=='input_SRAM_wr_en':
        return '顶层实际接 input_counter_update（单拍），用于输入初始化计数；与写控制器同名三拍写使能含义不同。'
    if ident in ('sram_combo_512x128','sram_combo_512x64') and n=='rst_n':
        return '端口已声明但模块内部未使用；不会清除 SRAM 内容或 Q。'
    if ident=='sram_combo_1024x128' and n=='rst_n':
        return '仅异步清除 rd_en_d1，从而屏蔽 Q；SRAM 宏无复位输入，存储内容保持。'
    if ident=='DAA_ha' and n=='a': return '半加器第一个 1bit 输入，组合逻辑。'
    if ident.startswith('mult_unsigned') and n in ('A','B','Z'):
        return {'A':'12bit 无符号组合乘法操作数 A。','B':'12bit 无符号组合乘法操作数 B。','Z':'24bit 无符号组合乘积；无时钟、复位或 valid。'}[n]
    if ident=='Digit_ACC' and n=='quantizer_hand_shake': return '高有效同步清 acc_out，优先于 compute_en；内部乘积寄存器 out 仍每拍更新。'
    if ident=='weight_init_buffer' and n=='SRAM_init': return '权重初始化阶段使能；顶层连接 Controller.Weight_SRAM_init。'
    if ident=='weight_init_buffer' and n=='weight_SRAM_wr_data': return '256bit 组包；sram_input_en=0 的上升沿整条总线清零，跨域接收必须在此之前完成。'
    if ident=='quantizer' and n=='clk': return 'clk_200M，上升沿采样；out_valid 来自计算域。'
    if ident in ('input_init_buffer','weight_init_buffer') and n=='clk': return 'clk_200M，上升沿采样 16bit 初始化数据。'
    if ident=='vip_dut_if' and n=='clk': return '测试平台 clk_200M；mck 在上升沿执行，input #1step、output #0。'
    if ident=='vip_dut_mon_if' and n=='clk': return '测试平台 clk_1G；pck 在上升沿前 #1step 采样内部监视信号。'
    if n.endswith('_o') or n.endswith('_i'):
        b=n[:-2]
        if b in PORTS: return '验证接口连线：'+PORTS[b]
    patterns=[
      (r'EDN([01])',lambda x:f'分支 {x} 的有效地址个数，0..16；EDN_generator 在对应 compute_finish 沿锁存 16-Digit_sparsity。'),
      (r'Digit_sparsity([01])',lambda x:f'分支 {x} 的稀疏位置总数，0..16；对应 ITSB{x}_load 沿锁存；复位值 16。'),
      (r'Zero_counter_?([01])',lambda x:f'分支 {x} 的 15×4bit 稀疏前缀计数；对应 load 沿更新，其余时间保持。'),
      (r'D_left_most([01])',lambda x:f'分支 {x} 最左位置 k=15 的稀疏标志，随前缀计数一起锁存。'),
      (r'poping([01])',lambda x:f'分支 {x} 的有效地址弹出使能；受 EDN、等待状态、significance 边界和末段冻结屏蔽。'),
      (r'EDA_FIFO_loading([01])',lambda x:f'分支 {x} 地址 FIFO 并行装载；对应 squeeze phase=0，分支 0 还受 first_round_bubble 门控。'),
      (r'ITSB([01])_load',lambda x:f'分支 {x} BG/符号装载脉冲；同时更新检测器的该分支稀疏统计。'),
      (r'ITSB([01])_compute_finish',lambda x:f'分支 {x} 当前 compute 阶段完成；在相应上升沿允许 EDN 锁存已准备的下一组计数。'),
      (r'ITSB([01])_poping_finish',lambda x:f'分支 {x} 处于 compute 且 poping{x}=0；清除 ITSB 输出 digit 和 sign。'),
      (r'ITSB([01])_ED_output',lambda x:f'ITSB{x} 的原始 2bit 寄存 BG；ED_mux 按同分支 sign 取反/直通。'),
      (r'ITSB([01])_sign',lambda x:f'ITSB{x} 输出 BG 对应的完整激活符号。'),
      (r'EDA([01])',lambda x:f'分支 {x} 地址 FIFO 的 4bit 当前队头；为段内 k，不含 segment 高位。'),
      (r'EDA([01])_SRAM_(input|sign)',lambda x,y:f'第 {x} 片 EDA SRAM 的 64bit 符号读数据；两片拼接为 128bit，片 0 为低半。'),
      (r'data_wt_to_EDA([01])_SRAM',lambda x:f'MSD_processing 时输出 p_sign 的第 {x} 个 64bit 分片，其他情况下为 0；由外部写使能采样。'),
      (r'EDA([01])_SRAM_wr_en',lambda x:f'第 {x} 片 EDA SRAM 写使能：MSD_processing AND sign_wr_ext。'),
      (r'EDA([01])_SRAM_rd_en',lambda x:f'第 {x} 片 EDA SRAM 读使能：非 MSD_processing 时随 input_SRAM_en。'),
      (r'EDA([01])_(wr|rd)_addr',lambda x,y:f'第 {x} 片 EDA SRAM 的 {y} 地址；符号区域高 3bit 为 111，低 6bit 为 segment；其他路径用 EDA 子地址计数。'),
      (r'weight_load([01])',lambda x:f'分支 {x} 计算尾部的预取/装载脉冲；启动另一分支对应权重段，更新分支选择与 EDN_e。'),
      (r'weight_bank([0-3])_valid',lambda x:f'第 {x} 组两片权重 SRAM 的 256bit 组包就绪脉冲，来自 200M 域。'),
      (r'weight_bank([0-3])_wr_en',lambda x:f'第 {x} 组权重 SRAM 写使能；同步 valid 上升沿展宽为 3 拍。'),
      (r'effective_addr([01])',lambda x:f'分支 {x} 的 4bit 地址队头；poping{x} 时采样到 reg0，并把旧 reg0 保存为 reg1。'),
      (r'input_digit_p([0-7])',lambda x:f'token {x} 的已取反/直通 2bit BG，广播给该 token 的 16 个 Digit_ACC。'),
      (r'M0_LS([1-3])_shift_num',lambda x:f'配置移位字段 LS{x}；当前顶层有连线声明，但 quantizer 没有对应输入，尚未参与结果重建。'),
      (r'ITSB([01])_p0_ITSB_load',lambda x:f'监视 token0/分支{x} 的 ITSB_load。'),
      (r'ITSB([01])_p0_ITS_from_SRAM',lambda x:f'监视 token0/分支{x} 的 16×2bit 输入 tile。'),
      (r'AR([01])_effective_addr_layer([1-4])',lambda x,y:f'监视 Address_Router{x} 第 {y} 层组合输出，16×4bit；四层均无中间寄存器。'),
    ]
    for pattern,fn in patterns:
        hit=re.fullmatch(pattern,n)
        if hit: return fn(*hit.groups())
    return PORTS.get(n)
