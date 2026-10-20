"""Reviewed RTL behavior and illustrative, edge-sampled timing scenarios.

I = input sampled immediately BEFORE the named edge; O = output AFTER the edge.
These diagrams are static RTL derivations, not simulator waveform captures.
"""
from reviewed_ports import PORTS, port_description

SPECS = {}
P_BSC = '论文 §III-A、图 3–4（PDF 第 3 页）：BSC 的 tile 装载、符号相关稀疏检测、前缀计数及有效地址压缩。'
P_BPE = '论文 §III-B、图 5（PDF 第 3–4 页）：BG 取反、最低 BG 补偿、权重部分积和移位累加。'
P_SYS = '论文 §II、图 2（PDF 第 2 页）的系统连接。串行初始化/握手端口属于本仓库实现细节，论文未给出逐端口协议。'
P_IMPL = '属于本仓库实现支持逻辑；论文未单独定义此模块的端口或逐拍协议。下图依据 RTL。'
CLOCK = '核心计算域 clk=clk_1G；上升沿采样、rst_n 低有效异步复位。波形采用边沿采样约定：I 为该沿之前的输入，O 为该沿之后的输出；内部 pre/post 标签同理。未画出的控制信号按图前提固定。'


def diagram(title, rows, clock='clk', start=0):
    n=len(rows[0][1])
    assert all(len(r[1])==n for r in rows),title
    signals=[]
    if clock: signals.append({'name':clock,'wave':'P'+'.'*(n-1)})
    for row in rows:
        name,values=row[:2]
        bus=len(row)>2 and row[2]=='bus'
        wave=''; data=[]; prev=object()
        for val in values:
            if val==prev: wave+='.'
            elif not bus and val in (0,1,'x','z'): wave+=str(val)
            else: wave+='=';data.append(str(val))
            prev=val
        lane={'name':name,'wave':wave}
        if data: lane['data']=data
        signals.append(lane)
    footer = 'I: before edge; O: after edge. RTL-derived illustration.' if clock else 'Stable vectors / events; no clock implied. RTL-derived.'
    return {'signal':signals,'head':{'text':title,'tick':start},'foot':{'text':footer},'config':{'hscale':2}}


def wave(title, assumptions, explanation, rows, clock='clk', start=0):
    return {'title':title,'assumptions':assumptions,'explanation':explanation,'diagram':diagram(title.split('：')[0],rows,clock,start)}


def spec(name,purpose,paper,contract,waves,notes):
    SPECS[name]={'purpose':purpose,'paper':paper,'contract':contract,'waves':waves,'notes':notes}


config_wave=wave('Config CDC：单个配置 bit 的接收',
    'ena 已同步为 1；config_valid 在 E0 前变高，config_value=B 在 E0 至 E2 保持。图中的 pulse 是同步寄存器更新后的组合值。',
    'E0：第一级采样请求。E1：sync[1]=1，因此 config_ack=1、pulse=1。E2：General_config 才按沿前 pulse 移入 B，同时 pulse 归零。每次请求应经历拉高/确认/拉低/确认的完整过程。初始第一个脉冲还使 IDLE→CONFIG；随后 35 个脉冲填完 36bit。',
    [('I config_valid',[1,1,1,0,0,0]),('I config_value',['B']*6,'bus'),('O sync[2:0]',['001','011','111','110','100','000'],'bus'),('O config_ack',[0,1,1,1,0,0]),('O pulse',[0,1,0,0,0,0]),('O config register',['old','old','shift(B)','shift(B)','shift(B)','shift(B)'],'bus')])

spec('Accelerator_top',
    '芯片顶层：连接两时钟域、串行初始化接口、输入/符号/权重 SRAM、BSC、16 个 DAA 和结果读出。实际例化 16×8×16=2048 个 Digit_ACC。',
    P_SYS,
    'clk_1G 驱动 Controller、BSC、SRAM、DAA；clk_200M 驱动两个 init_buffer 与 quantizer。rst_n_1G 经三级 rst_sync 释放；rst_n_200M 直接使用。两域之间采用控制同步加宽数据保持协议；没有顶层 ready/valid 总线。',
    [config_wave],
    '- 处理阶段顺序：配置→权重初始化（mode=1 可跳过）→输入初始化→双缓冲计算→按 significance 握手读出。初始化和计算时长取决于配置、输入 valid 与 EDN。\n'
    '- input SRAM 为 2×512×128bit；符号 SRAM 为 2×512×64bit；weight SRAM 为 8×1024×128bit。\n'
    '- 输入组包、权重组包的逐拍协议分别见 [input_init_buffer](input_init_buffer.md)、[weight_init_buffer](weight_init_buffer.md)。\n'
    '- 计算接口见 [Engine](Digit_Sparsity_Exploiting_Engine.md)、[DAA](DAA.md)；输出边界见 [quantizer](quantizer.md)。\n'
    '- 论文的 SSS pre-scan、p=64 dense mode、IAG 及非线性单元，在该顶层未完整例化。不能把论文图 7 的调度周期直接套到此顶层。')

spec('rst_sync','三级异步置低、同步释放的计算域复位同步器。',P_IMPL,
    '输入 rst_n 拉低时无须等待时钟；释放时要求连续三个 clk 上升沿。输出用于其他寄存器的异步复位端。',
    [wave('Reset release：三个上升沿释放', 'E0 时 rst_n=0；E1 前释放复位。',
          'E1、E2、E3 后移位寄存器依次为 001、011、111；rst_n_x 在 E3 后变高。若任意时刻 rst_n 再拉低，三级寄存器和输出立即清零。',
          [('I rst_n',[0,1,1,1,1]),('O sync_rst_n_r',['000','001','011','111','111'],'bus'),('O rst_n_x',[0,0,0,1,1])])],
    '它只同步计算域的复位释放，不同步数据，也没有生成/分频时钟。')

spec('input_init_buffer','把 16 次 16bit 输入传输组装为一行 256bit 输入 SRAM 写数据。',P_IMPL,
    'clk=clk_200M；rst_n 低有效异步清计数器、valid 和数据。通常保持 SRAM_init=1、sram_init_finish=0，连续给出 16 拍 sram_input_en。',
    [wave('Input pack：最后四个槽位', '此前槽位 0..11 已写入；图开始时沿前计数器为 12。',
          'E3 沿前计数器为 15：写入最高 16bit 槽、计数回 0、valid 置 1。E4 无新输入时组包数据保持，valid 清零。',
          [('I sram_input_en',[1,1,1,1,0,0]),('I word',['D12','D13','D14','D15','-','-'],'bus'),('pre counter',[12,13,14,15,0,0],'bus'),('O valid',[0,0,0,1,0,0]),('O packed data',['partial','partial','partial','FULL','FULL','FULL'],'bus')],clock='clk_200M'),
     wave('Input last-slot stall：末槽停顿边界','槽位 0..14 已写入；E0 沿前 counter=15，但 sram_input_en=0。',
          'E0 仍然把 counter 清 0、valid 置 1，slot15 保持旧值；E1 再输入 D15 将写到 slot0。因此接口要求第 16 个采样沿仍有效；这项限制来自当前 RTL。',
          [('I sram_input_en',[0,1,0]),('pre counter',[15,0,1],'bus'),('O valid',[1,0,0]),('O updated slot',['none','slot0','none'],'bus')],clock='clk_200M')],
    '数据写入仅由 sram_input_en 门控，未再检查 SRAM_init。初始化结束/禁用时应撤销 sram_input_en。除末槽特殊回卷外，中间槽位可在 sram_input_en=0 时暂停。')

spec('weight_init_buffer','组装 256bit 权重数据，并按 bank0→bank1→bank2→bank3 轮换就绪脉冲。',P_IMPL,
    'clk=clk_200M；低有效异步复位。SRAM_init 在顶层接 Weight_SRAM_init。每组两片 128bit SRAM 合用一份 256bit 组包。',
    [wave('Weight pack：bank0 末槽及保持边界','沿前 counter=13、bank_sel=0；E2 完成第 16 个字，E3 撤销输入使能。',
          'E2：word15 写入、bank0_valid=1，bank_sel 同时变为 1。E3：所有 valid 清零，且整个 weight_SRAM_wr_data 清零。1G 域必须在此清零之前完成采样；本模块没有总线保持到 ack 的反馈。',
          [('I sram_input_en',[1,1,1,0,0]),('pre counter',[13,14,15,0,0],'bus'),('O bank_sel',[0,0,1,1,1],'bus'),('O bank0_valid',[0,0,1,0,0]),('O bank1_valid',[0,0,0,0,0]),('O packed data',['partial','partial','FULL','ZERO','ZERO'],'bus')],clock='clk_200M')],
    '- counter=15 时的回卷和 valid 产生未检查 sram_input_en，具有与输入组包相同的末槽停顿限制。\n'
    '- bank_sel 仅在复位时清零，在每次 counter=15 时递增；新一次 SRAM_init 不自动复位 bank_sel。\n'
    '- 四次完整组包分别写四个 bank 组，同一地址共组成 1024bit 权重行；地址递增由 Weight_SRAM_controller 的 bank3 事件触发。')

write_wave=wave('Write CDC：同步请求与三拍写使能',
    '接收域 E0 前 valid 上升，宽数据 D 保持；SRAM_init=1、input_SRAM_init_finish=0。脉冲与写使能行均为沿后状态。',
    'E1 后同步 pulse=1；E2 消费该 pulse，锁存数据并置内部写请求。写使能在 E2/E3/E4 后为 1，外接 SRAM 在 E3/E4/E5 采样写。input_counter_update 在 E4 后为 1，Controller 在 E5 更新地址，SRAM 同沿仍使用旧地址。',
    [('I valid',[1,1,1,0,0,0,0]),('I data',['D']*7,'bus'),('O sync pulse',[0,1,0,0,0,0,0]),('O data_sync',['old','old','D','D','D','D','D'],'bus'),('O wr_en',[0,0,1,1,1,0,0]),('O counter_update',[0,0,0,0,1,0,0])])
spec('Input_SRAM_wr_controller','把 200M 域输入组包 valid 同步到 1G 域，锁存数据并生成展宽写使能及地址更新脉冲。',P_IMPL,CLOCK,
    [write_wave],
    '- 数据寄存器只检查同步 pulse；写请求另外检查 SRAM_init 和 !input_SRAM_init_finish，因此写阶段之外也能锁存数据。\n'
    '- 宽数据采用 bundled-data 方式，必须覆盖从原始 valid 到 E2 接收的时间；本模块没有逐 bit 同步。\n'
    '- input_counter_update 才连接 Controller 的同名 input_SRAM_wr_en 端口。')

spec('digit_sparsity_detector','并行检测 8×16 个 BG，输出两缓冲对应的稀疏前缀计数、总数和符号。',P_BSC,CLOCK,
    [wave('Sparsity detect：分支独立锁存','MSD_processing=0；符号 SRAM 数据与 tile 同时稳定。tile A 有 11 个全 token 稀疏位置，tile B 有 16 个。',
          'E0 装载分支 0：同沿锁存 A 的前缀计数及总稀疏数 11。E2 装载分支 1：锁存 B 的总稀疏数 16。未被装载的分支保持。p_sign 为组合值，在 load 或上一拍 load 存在时有效，空闲后清零。',
          [('I ITSB0_load',[1,0,0,0,0]),('I ITSB1_load',[0,0,1,0,0]),('I tile',['A','A','B','B','-'],'bus'),('O sparsity0',[11,11,11,11,11],'bus'),('O sparsity1',[16,16,16,16,16],'bus'),('O p_sign window',[1,0,1,0,0])])],
    '- D[token,k]=1 当正数原 BG 为 00 或负数原 BG 为 11；D_reg[k] 是跨 8 token 的 AND，1 表示可跳过。\n'
    '- Zero_counter[j*4+:4]=sum(D_reg[0..j])，j=0..14；D_left_most=D_reg[15]；Digit_sparsity 为全部 16 项之和。两路 load 同时有效时分支 0 优先。\n'
    '- 寄存计数在 load 沿即更新；不要把论文 C1/C2/C3 三阶段机械地分配为本模块三个寄存级。\n'
    '- 论文 §III-B 明确保留最低 BG 的负数 11 补偿项；本模块缺少最低 BG 输入，当前逻辑对所有位组使用相同判定。详见 [论文与 RTL 差异](../PAPER_RTL_MAPPING.md)。')

spec('Address_Router','四层组合地址压缩网络加一个 16×4bit 并行装载/串行弹出 FIFO。',P_BSC,CLOCK,
    [wave('Address FIFO：装载、弹出、冻结','压缩结果的有效地址依次为 2、5、9，EDN=3；图示仅展示有效项。',
          'E0 装载完成后队头为 2。E1 消费沿前 2，沿后队头变 5。E2 冻结使队头保持。E3 消费 5，沿后变 9。E4 同时 load/pop 时装载优先，直接换到新队列头 1。',
          [('I load',[1,0,0,0,1]),('I poping',[0,1,1,1,1]),('I freezing',[0,0,1,0,0]),('O head',[2,5,5,9,1],'bus'),('consumed',['-','2','-','5','-'],'bus')])],
    '- 优先级：复位→EDA_FIFO_loading→freezing→poping→保持。四层路由是组合逻辑，共享一个 FIFO 装载寄存级。\n'
    '- poping 移动槽 0..14，最高槽 15 没有填零赋值，会保留旧值。因此必须由 EDN 限制读取次数。\n'
    '- 子地址 0 是合法有效地址；输出值 0 不能充当 empty 标志。')

spec('EDN_generator','在分支 compute_finish 沿将稀疏数转换为有效地址数；文件名为 EDA_generator.v。',P_BSC,CLOCK,
    [wave('EDN latch：有效个数更新','图示分支 0；分支 1 具有独立相同逻辑。复位后 EDN0=0。',
          'E0 没有 finish，EDN 保持 0。E1 消费稀疏数 11 得到 EDN=5。E2 稀疏数变为 16 但没有 finish，仍保持 5。E3 更新为 0。合法范围 0..16 内运算等价于 16-sparsity。',
          [('I sparsity0',[11,11,16,16,0],'bus'),('I compute_finish0',[0,1,0,1,1]),('O EDN0',[0,5,5,0,16],'bus')])],
    'RTL 通过 `{sparsity[4],~sparsity[3:0]}+1` 的 5bit 截断实现换算；没有 load/valid 端口。实际有效项数包含 0 和 16，Controller 中“数量减一”的旧注释不应作为接口定义。')

spec('ITSB','存储一个 token 的 16 个原始 2bit BG 和符号，并按 EDA 寄存选出一项。',P_BSC,CLOCK,
    [wave('ITSB：load、pop、freeze、finish','tile A 的 k=2 为 (BG=01,sign=0)，k=5 为 (BG=10,sign=1)。E0 前输出为 0。',
          'E0 只装载 tile。E1 按 EDA=2 输出 01/0。E2 freezing=1 保持旧输出；E3 输出 k=5。E4 poping_finish=1 清除输出，即使 freezing 和 poping 同时为 1。',
          [('I ITSB_load',[1,0,0,0,0]),('I EDA',[0,2,5,5,2],'bus'),('I poping',[0,1,1,1,1]),('I freezing',[0,0,1,0,1]),('I poping_finish',[0,0,0,0,1]),('O BG',['00','01','01','10','00'],'bus'),('O sign',[0,0,0,1,0])])],
    'load 与 pop 独立：同拍 load+pop 会装载新 tile，同时按旧 ITS/sign_reg 选出 digit。输出优先级为复位→poping_finish→freezing→poping→保持。这里不进行负数取反。')

spec('ED_mux','选择两个 ITSB 分支的当前/历史项，按激活符号取反，再将 digit 和 sign 各复制 16 份。文件名为 EAD_mux.v。',P_BSC+' '+P_BPE,CLOCK,
    [wave('ED mux：当前项与等待例外','选择分支 0，first_load=0。E0 的 poping0 把原 BG=10/sign=1 的变换值 01 保存到历史寄存器。',
          'E0 输出当前变换值 01，并保存历史 01。E1 Wait1_Exception 输入为 1，但延迟标志尚未生效，仍输出当前 10。E2 延迟标志为 1，输出历史 01。E3 恢复当前 11。每个输出都复制 16 份。',
          [('I raw BG',['10','10','00','11'],'bus'),('I sign',[1,0,0,0]),('I poping0',[1,0,0,0]),('I Wait1_Exception',[0,1,0,0]),('pre Wait1_d1',[0,0,1,0]),('O one BG copy',['01','10','01','11'],'bus'),('O sign copy',[1,0,1,0])])],
    '- 分支选择后优先级：Wait1_Exception_d1→历史；否则 poping_d1→当前；否则 first_load && EDN1_Exception→当前；否则 first_load→历史；其余→当前。\n'
    '- 历史寄存器在原始 poping 高时采样沿前 ITSB 输出。输出复制寄存器每拍更新，模块没有 valid 输出。\n'
    '- 变换值为 sign?~raw_bg:raw_bg，范围 0..3；最低 BG 的 +1 在 Digit_ACC 中完成。')

spec('Digit_Sparsity_Exploiting_Engine','集成检测器、两路地址 FIFO、EDN、每 token 两个 ITSB 及一个 ED_mux；输出压缩后的 digit/sign 广播数据。',P_BSC+' '+P_BPE,CLOCK,
    [wave('BSC chain：装载到连续有效项','外部控制给出合法局部序列：E0 装载 tile，E1 装载地址 FIFO；E2/E3 连续 pop。固定选择分支 0，无冻结/异常；有效地址为 2、5。',
          'E0 后 ITSB 和稀疏计数可用。E1 后 FIFO 队头为 2，EDN 锁存有效项数。E2 后 ITSB 输出 k2，FIFO 前进到 k5；E3 后 Engine 输出变换后的 k2，同时 ITSB 输出 k5；E4 后 Engine 输出 k5。这是局部输入/输出关系，外部 Controller 的首轮气泡和切换另见 Controller 文档。',
          [('I ITSB0_load',[1,0,0,0,0,0]),('I FIFO_load0',[0,1,0,0,0,0]),('I compute_finish0',[0,1,0,0,0,0]),('I poping0',[0,0,1,1,0,0]),('O EDA0',['old','k2','k5','tail','tail','tail'],'bus'),('O ITSB BG',['old','old','g(k2)','g(k5)','g(k5)','g(k5)'],'bus'),('O packed digits',['old','old','old','d(k2)','d(k5)','d(k5)'],'bus')])],
    '- 布局：副本 j/token i 的 digit 为 `[j*16+i*2+:2]`，sign 为 `[j*8+i]`。16 份为相同值广播，独立 token 数仍为 8。\n'
    '- 无 ready、valid、last_digit 或 BG 序号输出；last_digit/compute_en 在顶层由 Controller 直接送 DAA。\n'
    '- EDA0/1 是 FIFO 当前队头，digit 经 ITSB 和 ED_mux 寄存；同一时刻直接拼接二者会错位。权重地址控制器具有相应历史选择。\n'
    '- 最低 BG 负数 11 保留条件尚未接入 detector；不应将取反后的 00 无条件视为可删除计算项。')

spec('DAA_ha','1bit 组合半加器，供 Digit_ACC 的部分积加法使用。',P_BPE,
    '没有时钟、复位或握手；表中每列是不同稳定输入组合，输出在组合传播延迟后有效。',
    [wave('Half adder：组合真值表','依次施加 a/cin=00、01、10、11。','sum=a XOR cin；co=a AND cin。图中横轴为测试向量序号，不表示时钟周期。',
          [('a',[0,0,1,1]),('cin',[0,1,0,1]),('sum',[0,1,1,0]),('co',[0,0,0,1])],clock=None)],
    '没有任何寄存器；不能把该模块计为一个流水级。')

spec('Digit_ACC','2bit BG 与 4bit 权重 digit 的手工部分积逻辑，包含一个 7bit 结果寄存器和一个 14bit 累加寄存器。',P_BPE,CLOCK,
    [wave('Digit MAC：乘积寄存与累加','正激活 signbit=0，last_digit=0，MS_Dw=0，weight=3；E0 前 out=0、acc=0。',
          'E0 将 digit=1 的结果 3 存入 out；E1 累加旧 out=3，同时存入新结果 6。E2 compute_en=0，acc 保持，但 out 继续更新为 9。E3 累加旧 out=9，acc=12。E4 握手清零优先于 compute_en。',
          [('I input_digit',[1,2,3,0,0],'bus'),('I weight',[3]*5,'bus'),('I compute_en',[0,1,0,1,1]),('I handshake',[0,0,0,0,1]),('O out',[3,6,9,0,0],'bus'),('O acc_out',[0,3,3,12,0],'bus')])],
    '- 输入在 E_n 被采样生成 out 后，最早在 E_(n+1) 且 compute_en=1 时进入 acc_out；compute_en 对应旧 out。\n'
    '- ifadd1=last_digit & signbit；input_digit_add1 是 3bit，取值可达 4。符号恢复在 out<=±result。\n'
    '- 权重部分积解释由 MS_Dw 决定；当前门级算术未在本文做穷举等价验证，公式层面的期望乘积与具体加法器实现应分别验证。\n'
    '- 只执行 acc_out+out，未包含 BG 位权左移、完整 INT8 权重重建或饱和；14bit 溢出截断。')

spec('DAA','8 token×16 输出列的 Digit_ACC 阵列；输入 BG 沿行广播、4bit 权重沿列广播。',P_BPE,CLOCK,
    [wave('DAA enable：控制打一拍','signbit=0、last_digit/MS_Dw 保持 0；weight_row 的示例列为 3。图示一个 PE，E0 前累加为 0。',
          'E0 输入 digit=1、compute_en=1：子 PE 寄存乘积 3，DAA 同时把使能存为 1。E1 子 PE 使用旧 compute_en_d1 累加乘积 3。E1 的外部使能为 0，使 E2 保持。E3 使用 E2 的使能累加 E2 乘积 9。',
          [('I digit',[1,2,3,0],'bus'),('I compute_en',[1,0,1,0]),('pre compute_en_d1',[0,1,0,1]),('O PE out',[3,6,9,0],'bus'),('O PE acc',[0,3,3,12],'bus')])],
    '- compute_en、last_digit、MS_Dw、quantizer_hand_shake 都在 DAA 内打一拍；digit、signbit 和 weight_row 直接接子 PE。\n'
    '- 因此模式/最低 BG 控制必须在目标 digit 被子 PE 采样前一拍到达；不能把所有 DAA 输入假设为天然同拍对齐。\n'
    '- 输出映射 `(token*16+column)*14+:14`；16 个顶层 DAA 合计输出 28672bit。\n'
    '- 外部握手在 E_n 被 DAA 延迟，子 PE 在 E_(n+1) 清 acc。')

spec('quantizer','锁存 2048 个 14bit 累加槽，再串行移位输出；当前实现没有算术量化。',P_SYS,
    'clk=clk_200M；rst_n 低有效异步清零。out_valid 经过一个寄存器；hand_shake=(~quantization_out)&out_valid_sync。图中 D_i 表示输入总线第 i 个 14bit 槽。',
    [wave('Quantizer start：接收与首个结果','E0 前空闲；out_valid 在 E0 前变高，output_from_DAA 保持 D0..D2047，E1 后上游撤销 out_valid。',
          'E0 同步 out_valid；E1 消费 hand_shake、锁存整个结果向量、置 quantization_out=1 和 hand_shake_d1=1，此时 Q_out 仍为 0。E2 才输出 D0，之后逐拍输出 D1、D2。',
          [('I out_valid',[1,1,0,0,0]),('O out_valid_sync',[1,1,0,0,0]),('O hand_shake_d1',[0,1,0,0,0]),('O quantization_out',[0,1,1,1,1]),('O counter',[0,0,1,2,3],'bus'),('O Q_out',['0','0','D0','D1','D2'],'bus')],clock='clk_200M'),
     wave('Quantizer end：最后一项与 valid 边界','此前已连续读出；out_valid_sync 已归零。E0 沿前 counter=1021。',
          'E0/E1 后输出 D1021/D1022，quantization_out 仍为 1。E2 沿前 counter=1023：输出 D1023，同时 counter 回 0、quantization_out 清 0。E3 Q_out 清零。因此 post-edge 观察下数据有效窗口比 quantization_out 晚一拍。',
          [('pre counter',[1021,1022,1023,0],'bus'),('O counter',[1022,1023,0,0],'bus'),('O quantization_out',[1,1,0,0]),('O Q_out',['D1021','D1022','D1023','0'],'bus')],clock='clk_200M')],
    '- 实际只推进 1024 次，尽管寄存器装入 2048 个槽；单次事务未读出高半部分。\n'
    '- 数据/valid 的首尾错拍是实际赋值顺序产生的行为；消费端必须明确采用哪一拍，建议在后续 RTL 修改中统一有效信号与数据。\n'
    '- out_valid 若一直保持到读出结束，空闲后会再次握手。Controller 应在接收到 hand_shake_d1 后撤销结果就绪。\n'
    '- out_valid 只有一级寄存，宽总线跨域直接锁存；本图未给出 CDC 可靠性证明。')

spec('Controller','解析 36bit 串行配置，调度双缓冲 squeeze/compute、输入与符号 SRAM、权重预取和按 significance 的结果握手。',P_SYS+' '+P_BSC,CLOCK,
    [config_wave,
     wave('Controller phase：EDN0=5 的计算阶段','当前状态 CS/CW，分支 0 compute；EDN0=5，second_round_bubble=1；无末段冻结和 significance_finish_ext。pre 行均为相应沿之前的组合控制。',
          'phase 0/1 没有输入读请求。phase 2=EDN-3 开始读下一 tile；phase 3=EDN-2 继续读并拉高 ITSB0_load/weight_load0；phase 4=EDN-1 发 compute_finish。完成沿后 phase 回 0，状态机按另一分支 squeeze_finish 决定切换或 SS。',
          [('pre phase0',[0,1,2,3,4],'bus'),('pre ITSB0_SRAM_en',[0,0,1,1,0]),('pre ITSB0_load',[0,0,0,1,0]),('pre weight_load0',[0,0,0,1,0]),('pre compute_finish0',[0,0,0,0,1]),('O phase0',[1,2,3,4,0],'bus')]),
     wave('Controller sparse phase：EDN0=0..3','分支 0 compute，EDN0 固定在 0..3；无冻结或 significance 等待。',
          '计算 phase 仍走 0、1、2 三拍：phase0/1 读取，phase1 装载，phase2 完成。实际 pop 次数由 EDN 另行限制；EDN=0 不弹出。因此“阶段长 3 拍”与“有效乘法数 EDN”需分开计数。',
          [('pre phase0',[0,1,2],'bus'),('pre ITSB0_SRAM_en',[1,1,0]),('pre ITSB0_load',[0,1,0]),('pre compute_finish0',[0,0,1]),('O phase0',[1,2,0],'bus')])],
    '''**配置切片（以赋值为准）**

| 位段 | 字段 | 当前代码解释 |
| --- | --- | --- |
| [2:0] | significance | 编码 0..6 对应 2..8 个 2bit BG；7→0，为不适用配置 |
| [4:3] | weight_significance | 等于 0 时 MS_Dw=1 |
| [12:5] | ntokens | N_round 的终止配置；名称与“每轮 8 token”一起解释 |
| [18:13] | input_seg | 16 元素段数；feature_num=input_seg<<4 |
| [22:19] | output_seg | 已解析，后续主控制逻辑未使用 |
| [26:23], [30:27], [32:31] | LS1/LS2/LS3 shift | 输出移位配置，但未接入 quantizer |
| [34:33] | mode | 1 跳过权重初始化；2 令 processing_finish 恒为 0，并改变 accumulation_finish 清除 |
| [35] | first_weight_column_produce | 选择 EDA 子地址计数方向 |

**状态与调度**

| 状态 | 分支 0 / 分支 1 | 转移条件（按优先级） |
| --- | --- | --- |
| IDLE | 空闲 | config pulse→CONFIG |
| CONFIG | 串行配置 | counter=35：mode=1→SRAM_INITIAL，否则→WEIGHT_SRAM_INITIAL |
| WEIGHT_SRAM_INITIAL | 权重写入 | weight_init_finish→SRAM_INITIAL |
| SRAM_INITIAL | 输入写入 | sram_init_finish→SC |
| SC | squeeze / compute | finish→IDLE；s0完成且c1未完→WC；两者完成→CS；仅c1完成→SS |
| WC | wait / compute | finish→IDLE；s0与c1完成→CS |
| CS | compute / squeeze | finish→IDLE；s1完成且c0未完→CW；两者完成→SC；仅c0完成→SS |
| CW | compute / wait | finish→IDLE；s1与c0完成→SC |
| SS | squeeze / squeeze | finish→IDLE；两s完成→WC；仅s1完成→SC；仅s0完成→CS |

- ena_sync[1]=0 时无条件返回 IDLE。图中的 finish 指 processing_finish。
- 无冻结/握手停顿时，squeeze 为 3 拍，compute 为 max(3,EDN) 拍。pop 序列跨状态推进，不能只依据状态名重建 digit valid。
- `compute_en=(ITSB0_compute|ITSB1_compute)&second_round_bubble`。它没有逐项 AND EDN，因此零项/尾部气泡由 ITSB 输出清零等路径处理。
- `MSD_processing=(Significance_counter==0) & (Input_seg_counter!=input_seg-1) & (Input_seg_counter!=input_seg-2)`；`last_digit=(Significance_counter==input_significance_config-1)`。MSD/LSBG 行为不能仅从名称推断。
- `weight_load1` 锁存 EDN0 并选择权重分支 0；`weight_load0` 锁存 EDN1 并选择分支 1。
- 结果就绪在 significance_finish 后两拍置位并等握手；此时暂停跨 significance 推进。它不是整个矩阵唯一一次 done。
- 论文图 7–8 的 SSS pre-scan 与 dense/sparse 动态切换未在此状态机完整实现。''')

spec('Weight_SRAM_controller','完成四组权重 SRAM 的跨域写请求、初始化地址、按有效子地址的读取和双分支历史选择。',P_SYS+' '+P_BSC,CLOCK,
    [wave('Weight read address：当前项与历史项','weight_branch_select=0、segment=2，Weight_load_Counter 非零；正常读使能另由控制器产生。',
          'E0 pop 地址 2 后，reg0=2，完整地址为 2*16+2=34。E1 pop 地址 5 后地址为 37，同时 reg1=2。E2 采样 Wait1_Exception 后延迟标志为 1，组合地址选择 reg1，回到 34。E3 恢复 reg0，地址为 37。',
          [('I poping0',[1,1,0,0]),('I effective_addr0',[2,5,9,9],'bus'),('I Wait1_Exception',[0,0,1,0]),('O reg0',[2,5,5,5],'bus'),('O reg1',[0,2,2,2],'bus'),('O Weight_addr',[34,37,34,37],'bus')]),
     wave('Weight write：bank0 的同步写窗口','weight_load_st=1；图示 bank0 有一次 valid，其他 bank valid 为 0，宽数据保持。',
          'E1 后同步 pulse=1；E2 锁存数据并将脉冲移入 wr_en_d1[0]。bank0_wr_en 展宽到 E2/E3/E4 后，共 3 拍。bank0 不推进 Weight_wr_addr；四组写完后由 bank3 的 wr_en_d1[0] 推进。',
          [('I bank0_valid',[1,1,1,0,0,0]),('O sync pulse',[0,1,0,0,0,0]),('O wr_en_d1',['000','000','001','010','100','000'],'bus'),('O bank0_wr_en',[0,0,1,1,1,0]),('O data_sync',['old','old','D','D','D','D'],'bus')])],
    '- Weight_addr 是组合输出（尽管声明为 reg），由寄存的 segment、reg0/reg1、选择位决定。没有额外输出地址寄存级。\n'
    '- 地址选择优先级：Wait1_Exception_d1→reg1；否则 poping_d1→reg0；否则首项且 EDN1_Exception→reg0；否则首项→reg1；其余→reg0。\n'
    '- 读使能优先级：!processing→0；finish 扩展→0；weight_load0/1→1；EDN_e=0→0；计数达到 EDN_e-1→0；其余→1。新段请求优先于 EDN=0。\n'
    '- 初始化写使能没有被 weight_load_st 门控；该状态仅控制写地址/完成标志。上游须只在初始化时发 bank valid。\n'
    '- bank3 写请求移位寄存器最低位触发地址推进，早于三拍写窗口结束；跨多个字地址的写入覆盖关系应结合真实 SRAM 波形核验。')

for depth,width in [(512,128),(512,64),(1024,128)]:
    name=f'sram_combo_{depth}x{width}'
    gated=depth==1024
    spec(name,f'{depth}×{width}bit 单端口 SRAM 封装；正常模式固定 BIST=0、RTSEL=WTSEL=0。',P_IMPL,
         'clk=clk_1G；宏在有效上升沿采样地址和控制，Q 在宏的 CLK→Q 延迟后稳定。'+('rst_n 只复位 rd_en_d1，不清存储器。' if gated else 'rst_n 在该封装中未使用。'),
         [wave('SRAM wrapper：写后读与禁用',
               '正常模式；E0 写地址 A 的 D，E1 读 A；E2 禁用，E3 再读 A。不画工艺模型的模拟延迟。',
               'wr_en 优先选择写地址，CEB=~(wr_en|rd_en)，WEB=~wr_en。E1 读沿后 Q 得到 D。'+('512 深度封装直接传出宏 Q；E2 禁用后保留原读值。' if not gated else '1024×128 封装在 E2 后 rd_en_d1=0 时把外部 Q 强制为 0。'),
               [('I wr_en',[1,0,0,0]),('I rd_en',[0,1,0,1]),('I address',['A']*4,'bus'),('I wr_data',['D']*4,'bus'),('CEB',[0,0,1,0]),('WEB',[0,1,1,1]),('O Q',['0' if gated else 'old','D','0' if gated else 'D','D'],'bus')])],
         '- wr_en=rd_en=1 时执行写；没有并行读端口。\n'
         + ('- Q=(rd_en_d1)?Q_out:0；同时读写时 rd_en_d1 仍为 1，会暴露宏的写周期输出，不能把它当作独立读结果。\n' if gated else '- Q 直接接 SRAM 宏输出，禁用时保持先前值；上电未写/未读的位置为未知值。\n')
         + '- 这里给出功能采样时序。tSU/tH/tCD 和最小脉宽由带指定工艺角的模型及目标库决定，未从名称推定工作频率。')

for depth,width in [(512,128),(512,64),(1024,128)]:
    name=f'TS1N28HPCUHDHVTB{depth}X{width}M4SB'
    spec(name,f'{depth}×{width}bit 工艺 SRAM 仿真模型；含正常/BIST 地址数据选择、时序检查和可选初始化/故障处理。',P_IMPL,
         'CLK 上升沿读写；CEB/WEB 低有效；没有复位端口。图中 Q 指宏 CLK→Q 延迟后稳定值。参数和编译宏会改变仿真延迟/初始化行为。',
         [wave('SRAM macro：正常模式写读','BIST=0；E0 写 A=D，E1 读 A，E2 CEB=1 禁用，E3 再读 A。初始 Q 未定义。',
               'CEB=0、WEB=0 写存储阵列；CEB=0、WEB=1 读出；CEB=1 不访问。Q 在写/禁用周期保持旧值；未初始化读、非法地址或 timing violation 可产生 X。',
               [('I BIST',[0,0,0,0]),('I CEB',[0,0,1,0]),('I WEB',[0,1,1,1]),('I A',['A']*4,'bus'),('I D',['D']*4,'bus'),('O Q',['old','D','D','D'],'bus')],clock='CLK')],
         '- BIST=1 时切换到 AM、DM、CEBM、WEBM；CLK 和 Q 仍共用。封装固定 BIST=0。\n'
         '- RTSEL/WTSEL 是工艺宏调节接口；本仓库只使用 00。\n'
         '- specify 区包含 tCD/tHOLD、setup/hold、周期/脉宽检查；本页末尾记录当前 ff/0.99V/0°C 文件的参数，不推广到其他工艺角。\n'
         '- 无 rst_n 端口；外部系统复位不会擦除 memory。三个模型的端口结构相同，深度/宽度不同。')

for bits in [3,4,12]:
    for kind in ['RTL','mapped']:
        ident=f'MUL_{bits}b_{kind}'
        spec(ident,f'{bits}bit×{bits}bit 无符号乘法器，输出 {2*bits}bit 寄存乘积。'+('RTL 参数 BIT_WIDTH 可覆盖。' if kind=='RTL' else '这是标准单元映射后版本，位宽固定。'),
             '独立乘法器面积分析实验；用于背景面积对比，未在 Accelerator_top 中例化。',
             'clk 上升沿采样；没有 reset、enable 或 valid。RTL 的 o<=a*b 在每个上升沿更新；网表以输出触发器实现同一寄存边界。',
             [wave('Registered multiply：每拍一个结果','第一列之前 o 为未知；数字例子适用于所有三种位宽。',
                   'E0 沿采样 a=2、b=3，沿后 o=6。E1 沿采样 3×1 得到 3。输入在一个采样沿之后改变，要等下一沿才能改变 o。横轴采用沿前输入/沿后输出约定，因此同列展示一个采样事务。',
                   [('I a',[2,3,0,1],'bus'),('I b',[3,1,5,1],'bus'),('O o',[6,3,0,1],'bus')])],
             '没有复位时，第一次有效时钟沿之前输出未定义。'+('参数宽度在端口表中按默认值展开。' if kind=='RTL' else '运行网表仿真需要相应 DFQ/组合标准单元库；本文没有声明网表时序或形式等价验证完成。'))

for ident in ['mult_unsigned_mapped','mult_unsigned_GENERIC_REAL_formal','mult_unsigned_GENERIC_formal']:
    spec(ident,'12bit×12bit 无符号组合乘法子模块，输出 24bit。'+('GENERIC 包装器只例化 GENERIC_REAL。' if ident=='mult_unsigned_GENERIC_formal' else '由综合/形式流程生成的组合网络。'),
         '独立乘法器面积/形式分析资料，未在加速器顶层例化。',
         '没有时钟、复位或 valid；输入变化后经组合传播得到 Z。下图横轴是稳定输入向量序号。',
         [wave('Combinational multiply：传播关系','示例 A/B 为 2/3、3/1、0/5。','Z=A*B；图不表示额外寄存级，也不宣称门级物理延迟为零。',
               [('A',[2,3,0],'bus'),('B',[3,1,5],'bus'),('Z',[6,3,0],'bus')],clock=None)],
         'mapped 版本依赖工艺标准单元；formal 版本属于验证产物。与 MUL_12b 的区别是没有输出触发器。')

spec('tb','无外部端口的 UVM 仿真顶层，例化 Accelerator_top、两个时钟 VIP、两个复位 VIP、驱动接口和内部监视接口。',P_IMPL,
     '两个 VIP 分别驱动 clk_1G/clk_200M；tb 自身只做连接，时钟周期和复位长度由 VIP 配置/驱动决定。',
     [config_wave],
     '- 图示 tb 内连接的 DUT 配置事务，信号不是 tb 的外部端口。\n'
     '- dut_if 使用 clk_200M；dut_mon_if 使用 clk_1G。内部探针覆盖 token0 ITSB、前缀计数、EDN、四层路由和控制器地址。\n'
     '- WAVES/VCS/IRUN 条件编译控制波形输出；UVM 驱动、scoreboard 与 C 参考模型为验证组件，不属于可综合端口模块。')

spec('test','无端口 SystemVerilog program：在 initial 块调用 run_test()，由 UVM 选择并运行测试。',P_IMPL,
     '本声明没有时钟/reset；initial 在仿真启动时执行。',
     [wave('UVM entry：启动事件顺序','横轴表示事件阶段，非等长时钟周期。','program 的 initial 调用 run_test；随后测试的阶段/objection 决定运行和结束。该源码没有固定结束拍数。',
           [('event',['start','run_test','UVM phases','finish'],'bus')],clock=None)],
     'tc_base/tc_00_000、agent、driver、monitor、scoreboard、sequence 等是 UVM class，不定义硬件 input/output 端口；接口信号见 vip_dut_if / vip_dut_mon_if。')

spec('clk_vip_if','时钟验证接口，包含内部 logic clk_o 和 ref_o；没有声明外部端口。',P_IMPL,
     'initial 将 clk_o=1；实际翻转由外部 clk_vip 驱动。ref_o 在本接口内没有初始化或连续驱动。',
     [wave('Clock VIP：初值与外部驱动','图示外部驱动随后翻转 clk_o；T_high/T_low 由 VIP 配置决定。','初始化只产生高电平，接口自身没有 always 振荡器；ref_o 没有驱动时为 X。',
           [('clk_o',[1,0,1,0,1]),('ref_o',['x']*5)],clock=None)],
     'clk_o、ref_o 是 interface 内部成员，不在外部端口表中。virtual interface typedef 供 UVM 组件连接。')

spec('rst_vip_if','复位验证接口，内部成员 rst_o（高有效）与 rst_n_o（低有效），没有外部端口。',P_IMPL,
     'initial 设置 rst_o=1、rst_n_o=0；后续复位动作由外部 rst_vip 驱动。',
     [wave('Reset VIP：初始化与释放示例','图示 VIP 驱动将两个成员互补释放；该互补关系并非接口中的 assign。','接口只给出初值；释放时间与再次断言取决于验证配置。',
           [('rst_o',[1,1,0,0]),('rst_n_o',[0,0,1,1])],clock=None)],
     '两个 logic 成员没有自动互补连线；VIP 驱动负责同时维护正确极性。')

spec('vip_dut_if','UVM 驱动/采样接口，将内部 b* 驱动变量通过连续赋值送到 DUT 外部控制和初始化端口。',P_IMPL,
     'clk 接 clk_200M；mck @(posedge clk)，default input #1step output #0。输入在沿前一步采样，驱动在当前 clocking event 输出区域更新。',
     [wave('DUT interface：clocking block 采样','图示 mck 一个输出更新及下一个沿前输入采样。','在同一上升沿，monitor/driver 读取的是 #1step 的旧输入样本；output #0 更新 bConfigValid 后通过 assign 驱动 config_valid_o。DUT 的 1G 域接收见 Controller 配置 CDC 图。',
           [('pre bConfigValid',[0,1,1,0]),('post driven value',[1,1,0,0]),('sample config_ack',[0,0,1,1])])],
     '- 内部 bEnable/bConfigValid/bConfigValue/bSramInputEn 和两路 16bit 初始化数据初值均为 0。\n'
     '- PNUM=8、BNUM=128、OUT_W=14 为接口参数；只有 OUT_W 直接决定 Q_out_i 端口位宽，不能用 BNUM 推断硬件 PE 总数。')

spec('vip_dut_mon_if','UVM 只读内部探针接口，监视 BSC token0、两路地址压缩和 Controller 计数器。',P_IMPL,
     'clk 接 clk_1G；pck @(posedge clk)，input #1step。因此读到寄存器更新前的状态。',
     [wave('Monitor interface：沿前与沿后区分','E0 前 EDN0=0，E0 compute_finish0=1 且 sparsity0=11；之后无更新。',
           'E0 的 pck 样本仍为旧 EDN0=0；DUT 在同沿 NBA 后更新为 5。E1 的 pck 才采到 5。分析 monitor 日志时需明确这个采样偏移。',
           [('I compute_finish0',[1,0,0]),('sampled EDN0',[0,5,5],'bus'),('post DUT EDN0',[5,5,5],'bus')])],
     '所有端口均为 input；AR*_effective_addr_layer* 是组合探针，Zero_counter_*/EDN* 是寄存状态。接口默认 BNUM=128 与当前 DUT b=256 不一致，但这些探针位宽按实际显式声明列出。')
