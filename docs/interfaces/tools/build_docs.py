#!/usr/bin/env python3
"""Extract this repository's HDL ports and build reviewed interface documentation.

This is a deliberately repository-scoped declaration extractor, not an HDL
elaborator. It preserves source ranges, checks every port against reviewed
annotations, and rejects unsupported width expressions rather than guessing.
"""
import argparse
import ast
import hashlib
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / 'docs/interfaces'
BASE = 'eff876e024cc9f187e6940b9a050b7b61fa82645'


def uncomment(s):
    return re.sub(r'/\*.*?\*/|//[^\n]*', lambda m: re.sub(r'[^\n]', ' ', m[0]), s, flags=re.S)


def evaluate(expr, constants):
    expr = re.sub(r'`(\w+)', lambda m: '(' + str(constants[m[1]]) + ')', expr)
    tree = ast.parse(expr.strip(), mode='eval')
    def visit(n):
        if isinstance(n, ast.Expression): return visit(n.body)
        if isinstance(n, ast.Constant) and isinstance(n.value, int): return n.value
        if isinstance(n, ast.Name): return int(constants[n.id])
        if isinstance(n, ast.UnaryOp) and isinstance(n.op, ast.USub): return -visit(n.operand)
        if isinstance(n, ast.BinOp):
            a, b = visit(n.left), visit(n.right)
            if isinstance(n.op, ast.Add): return a+b
            if isinstance(n.op, ast.Sub): return a-b
            if isinstance(n.op, ast.Mult): return a*b
            if isinstance(n.op, (ast.Div, ast.FloorDiv)): return a//b
            if isinstance(n.op, ast.LShift): return a<<b
        raise ValueError('Unsupported width: '+expr)
    return visit(tree)


def constants():
    out = {}
    for n, val in re.findall(r'^\s*`define\s+(\w+)\s+([^\n]+)', uncomment((ROOT/'rtl/config1.v').read_text()), re.M):
        out[n] = evaluate(val.strip(), out)
    return out


def inventory():
    result = []
    for path in sorted(ROOT.rglob('*')):
        if path.suffix not in ('.v', '.sv') or 'docs' in path.relative_to(ROOT).parts: continue
        # This catalogue describes the original ASIC design. The independent
        # FPGA core and its testbench are documented in docs/DSP_PACKING_CN.md.
        # Keep detecting changes/new declarations everywhere else.
        relative = path.relative_to(ROOT)
        if relative.parts[:2] in (('rtl', 'dsp'), ('tests', 'dsp')) or relative.parts[0] == 'build':
            continue
        raw = path.read_text()
        clean = uncomment(raw)
        for match in re.finditer(r'^[ \t]*(module|interface|program)\s+(\w+)\b', clean, re.M):
            kind, name = match.group(1,2)
            end = re.search(r'\bend'+kind+r'\b', clean[match.end():])
            if not end: raise ValueError(f'Unclosed {name}')
            finish = match.end()+end.end()
            body = clean[match.start():finish]
            header = body[:body.index(';')+1]
            params = constants()
            for pn,pv in re.findall(r'\bparameter\s+(?:integer\s+)?(\w+)\s*=\s*(\d+)\b', body): params[pn] = int(pv)
            ports = []
            if re.search(r'\b(input|output|inout)\b', header):
                chunks = re.split(r'\b(input|output|inout)\b', header)
                declarations = [(chunks[i],chunks[i+1]) for i in range(1,len(chunks),2)]
            else:
                declarations = re.findall(r'^\s*(input|output|inout)\s+([^;]+);', body, re.M)
            header_names = set(re.findall(r'\b\w+\b', header))
            seen = set()
            for direction,decl in declarations:
                text = re.sub(r'\[[^\]]+\]','',decl)
                text = re.sub(r'\b(wire|reg|logic|signed|unsigned)\b','',text)
                names = [p for p in re.findall(r'\b[A-Za-z_]\w*\b',text) if p in header_names and p not in seen]
                if not names: continue
                width = re.search(r'\[([^\]]+)\]',decl)
                expr = width[1].strip() if width else ''
                if width:
                    hi,lo = expr.split(':')
                    bits = abs(evaluate(hi,params)-evaluate(lo,params))+1
                else: bits = 1
                signed = bool(re.search(r'\bsigned\b',decl))
                for p in names:
                    if p not in header_names or p in seen: continue
                    seen.add(p)
                    loc = re.search(r'\b'+re.escape(p)+r'\b', clean[match.start():finish])
                    ports.append({'name':p,'direction':direction,'range':expr,'bits':bits,'signed':signed,
                                  'line':clean[:match.start()+loc.start()].count('\n')+1})
            rel = path.relative_to(ROOT).as_posix()
            suffix = ''
            if '/RTL/' in rel: suffix = '_RTL'
            elif '/RC/' in rel: suffix = '_mapped'
            elif '/fv/' in rel: suffix = '_formal'
            ident = name+suffix
            result.append({'id':ident,'name':name,'kind':kind,'path':rel,'line':clean[:match.start()].count('\n')+1,
                           'end_line':clean[:finish].count('\n')+1,'ports':ports,
                           'source_sha256':hashlib.sha256(raw.encode()).hexdigest()})
    if len({m['id'] for m in result}) != len(result): raise ValueError('Duplicate document ID')
    return result


def link(m):
    return f"../../../{m['path']}#L{m['line']}-L{m['end_line']}"


def build():
    from reviewed_specs import SPECS, PORTS, port_description
    modules = inventory()
    expected = {m['id'] for m in modules}
    if expected != set(SPECS):
        raise ValueError(f'Missing specs {expected-set(SPECS)}; stale specs {set(SPECS)-expected}')
    (OUT/'modules').mkdir(parents=True,exist_ok=True)
    (OUT/'waves').mkdir(exist_ok=True)
    for m in modules:
        s = SPECS[m['id']]
        rows = []
        for p in m['ports']:
            desc = port_description(m,p)
            if not desc: raise ValueError(f"Missing port description: {m['id']}.{p['name']}")
            rng = '``['+p['range']+']``' if p['range'] else '标量'
            rows.append(f"| `{p['name']}` | {p['direction']} | {rng} → {p['bits']} bit | {'signed' if p['signed'] else 'unsigned'} | {desc.replace('|','&#124;')} |")
        text = [f"# {m['name']}：端口与时序",'',f"源码：[`{m['path']}`]({link(m)})；类别：`{m['kind']}`；分析基线：`{BASE[:7]}`。",'',s['purpose'],'',
                '## 论文对应','',s['paper'],'','## 时钟、复位与接口约定','',s['contract'],'','## 完整端口定义','',
                '位宽按当前 `rtl/config1.v` 和模块默认参数展开；signed/unsigned 表示声明类型，数值解释以端口说明为准。','']
        if rows: text += ['| 端口 | 方向 | 声明范围 / 当前位宽 | 类型 | 含义与采样/有效条件 |','| --- | --- | --- | --- | --- |',*rows]
        else: text += ['该声明没有外部输入输出端口；内部驱动/监视接口见下方时序说明。']
        text += ['','## 时序图与逐拍说明','']
        for i,w in enumerate(s['waves'],1):
            wid=m['id']+('' if len(s['waves'])==1 else f'_{i}')
            (OUT/'waves'/f'{wid}.json').write_text(json.dumps(w['diagram'],ensure_ascii=False,indent=2)+'\n')
            text += [f"### {w['title']}",'',w['assumptions'],'',f"![{w['title']}](../waves/{wid}.svg)",'',f"[可编辑 WaveDrom 源文件](../waves/{wid}.json)",'',w['explanation'],'']
        text += ['## 边界条件与代码差异','',s['notes'],'','[返回模块索引](../README.md)','']
        if m['name'].startswith('TS1N28'):
            raw=(ROOT/m['path']).read_text()
            values={}
            for param,val in re.findall(r'specparam\s+(tCYC|tCKH|tCKL|tCS|tCH|tWS|tWH|tAS|tAH|tDS|tDH|tCD|tHOLD)\s*=\s*([^;]+)',raw):
                values[param]=val.strip()
            meaning={'tCYC':'最小时钟周期','tCKH':'最小高电平宽度','tCKL':'最小低电平宽度','tCS':'CEB 建立','tCH':'CEB 保持','tWS':'WEB 建立','tWH':'WEB 保持','tAS':'地址建立','tAH':'地址保持','tDS':'写数据建立','tDH':'写数据保持','tCD':'读 CLK→Q','tHOLD':'读旧值保持窗口'}
            text += ['## 当前工艺模型的时序参数','',
                     '来自当前文件的 `specify`，单位 ns（`timescale 1ns/1ps`）。适用 ff/0.99V/0°C 文件、未定义 `UNIT_DELAY` 和 `TSMC_CM_READ_X_SQUASHING` 的分支。定义后者时 tHOLD=tCD；实际仿真还取决于工具是否启用 specify/SDF。这些数值属于该宏模型，不能作为全芯片频率结论。','',
                     '| 参数 | 含义 | 当前值 / ns |','| --- | --- | --- |']
            text += [f'| `{k}` | {meaning[k]} | {v} |' for k,v in values.items()]
            text += ['']
        (OUT/'modules'/f"{m['id']}.md").write_text('\n'.join(text))
    (OUT/'inventory.json').write_text(json.dumps({'baseline':BASE,'macros':constants(),'units':modules},ensure_ascii=False,indent=2)+'\n')
    groups = {
        'RTL 主通路与控制':lambda m:m['path'].startswith('rtl/') and not ('sram_combo' in m['id'] or m['id'].startswith('TS1N28')),
        'SRAM 封装与工艺宏':lambda m:'sram_combo' in m['id'] or m['id'].startswith('TS1N28'),
        '独立乘法器与生成网表':lambda m:m['path'].startswith('Multiplier_area_analysis/'),
        '测试平台、接口与 program':lambda m:m['path'].startswith('sim/'),
    }
    index=['# 模块端口定义与时序图','',
           '本目录覆盖原ASIC设计；独立新增的 `rtl/dsp/` 核心与 `tests/dsp/` 测试平台见 [DSP packing接口、周期表与验证记录](../DSP_PACKING_CN.md)。生成器与校验器按此边界检查。','',
           f'分析基线：[`{BASE[:7]}`](https://github.com/wolf111108/chipds/tree/{BASE})；参考论文：Zhao 等，IEEE TCSI 2025，[DOI 10.1109/TCSI.2025.3601717](https://doi.org/10.1109/TCSI.2025.3601717)。','',
           f'覆盖 **33 个 Verilog module、4 个 SystemVerilog interface、1 个 program**，共 **{sum(len(m["ports"]) for m in modules)} 个外部端口定义、{sum(len(s["waves"]) for s in SPECS.values())} 张时序图**。RTL 版本、映射网表和形式分析包装模块分别列出。每个条目都有完整端口表、采样条件、时序图、逐拍说明和边界行为。','',
           '## 阅读入口','',
           '- [论文与 RTL 对应及已确认差异](PAPER_RTL_MAPPING.md)\n- [顶层接口](modules/Accelerator_top.md) → [Controller](modules/Controller.md)\n- [BSC 输出与时序](modules/Digit_Sparsity_Exploiting_Engine.md) → [DAA](modules/DAA.md) → [Digit_ACC](modules/Digit_ACC.md)\n- [初始化写入](modules/Input_SRAM_wr_controller.md)、[权重寻址](modules/Weight_SRAM_controller.md)、[结果串行读出](modules/quantizer.md)\n- [覆盖与验证记录](VALIDATION.md)','',
           '## 时序图约定','',
           '图由当前 RTL 静态推导，属于指定前提下的接口采样示意；没有标作仿真导出或物理时序签核。`I` 表示上升沿前输入，`O` 表示沿后输出，`pre/post` 表示内部状态的采样侧。SRAM Q 还需等待宏 CLK→Q 延迟。组合模块横轴为测试向量序号。','',
           '端口表保留原始宏/参数范围，并按当前 `config1.v` 或模块默认参数展开。`reg` 并不自动表示触发器，例如 Controller 的多项 output reg 与 Weight_addr 为组合逻辑。时钟域、复位值例外和真正的寄存边界写在各模块说明中。','',
           'SVG 可在 GitHub 文档中直接显示；对应 `waves/*.json` 是可编辑 WaveDrom 源文件。','']
    for title,pred in groups.items():
        index += [f'## {title}','','| 模块 / 声明 | 端口数 | 源码 |','| --- | ---: | --- |']
        for m in modules:
            if pred(m): index.append(f"| [{m['id']}](modules/{m['id']}.md) | {len(m['ports'])} | [{m['path']}](../../{m['path']}#L{m['line']}) |")
        index += ['']
    index += ['## 非端口模块文件','',
              '`config1.v` 定义宏，`filelist.f` 为编译文件表；UVM class/package、C 参考模型、综合脚本和报告不属于带硬件端口的 module。`clk_vip_if`、`rst_vip_if`、`tb` 和 `test` 的外部端口数为 0，页面说明其内部成员或启动事件。标准单元库中仅被例化、仓库未提供定义的 cell 不虚构端口契约。','',
              '## 当前关键参数','','| 参数 | 值 |','| --- | ---: |']
    index += [f'| `{k}` | {v} |' for k,v in constants().items()]
    index += ['','`NPE=1024` 与实际例化的 2048 个 Digit_ACC 不一致；面积/并行度统计应使用顶层生成实例数。','',
              '## 重建文档与图片','',
              '```sh\npython3 docs/interfaces/tools/build_docs.py\nnpm ci --prefix docs/interfaces/tools\nnpm run render --prefix docs/interfaces/tools\npython3 docs/interfaces/tools/validate_docs.py\n```','',
              '生成器从 HDL 提取端口，语义与波形来自人工核对的 `reviewed_ports.py` 和 `reviewed_specs.py`；仅重新生成不能替代源码变更后的语义复核。解析器限定于本仓库的声明风格，遇到未知位宽表达式会报错。','',
              '工具依赖锁定在 `tools/package-lock.json`，运行时不需要在线图像服务。所有工具与图源都只服务文档，未修改 RTL 或原有仿真入口。','']
    (OUT/'README.md').write_text('\n'.join(index))
    return modules


if __name__ == '__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--inventory-only',action='store_true')
    args=p.parse_args()
    if args.inventory_only:
        print(json.dumps(inventory(),ensure_ascii=False,indent=2))
    else:
        modules=build()
        print(f"Built {len(modules)} units, {sum(len(m['ports']) for m in modules)} ports")
