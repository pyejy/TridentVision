#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
yolo26m_fpga_macs.py — yolo26m FPGA 友好重构的逐层 MACs/参数预算计算器
=========================================================================
用法:  python yolo26m_fpga_macs.py            # 打印全部表格
输出:  1) 官方 yolo26m 复现验证 (@640² 应对上 37.7G MACs / 21.90M params)
       2) 官方 yolo26m @96² (引擎输入口径)
       3) FPGA 重构版 @96² 逐层表 (设计目标 350~450M MACs)
       4) 特征图总字节 (RMW 缩放用) 与 fps 投影输入
口径:  MACs = Ho·Wo·Cin·Cout·k² (乘加=1 MAC); params = Cin·Cout·k² (+bias 忽略)
       GFLOPs = 2×MACs (ultralytics 惯例)
纪律:  本脚本是 YOLO26M_FPGA_REARCH_SPEC.md 表格数字的唯一来源, 不许手算改数。
"""
import math

# ---------------------------------------------------------------- 层原语
def conv(name, res, cin, cout, k, s=1, n=1, note=""):
    """返回 (层记录列表, 输出分辨率)"""
    out = res // s
    return [dict(name=name, res=out, cin=cin, cout=cout, k=k, s=s, n=n, note=note)], out

def c3k2_fpga(name, res, cin, cout, e=0.5, n=1, note=""):
    """FPGA 合规 C3k2 (c3k=False, 无 attn):
       cv1 1x1 cin->2c; m: n×Bottleneck(c,c) 每个=2×3x3 c->c; cv2 1x1 (2+n)c->cout
       Bottleneck shortcut=ADD(引擎 M_ADD ✓, 0 MAC)"""
    c = int(cout * e)
    layers = []
    layers.append(dict(name=f"{name}.cv1 1x1", res=res, cin=cin, cout=2*c, k=1, s=1, n=1, note=""))
    for i in range(n):
        layers.append(dict(name=f"{name}.bn{i}.cv1 3x3", res=res, cin=c, cout=c, k=3, s=1, n=1, note="+ADD" ))
        layers.append(dict(name=f"{name}.bn{i}.cv2 3x3", res=res, cin=c, cout=c, k=3, s=1, n=1, note=""))
    layers.append(dict(name=f"{name}.cv2 1x1", res=res, cin=(2+n)*c, cout=cout, k=1, s=1, n=1, note="cat"))
    return layers, res

def c3k2_official(name, res, cin, cout, e=0.5, c3k=False, attn=False, n=1):
    """官方 C3k2 (验证用): c3k=True 时子块=C3k(c,c,2)=C3 结构(e=0.5 内部 2×Bottleneck)"""
    c = int(cout * e)
    layers = [dict(name=f"{name}.cv1 1x1", res=res, cin=cin, cout=2*c, k=1, s=1, n=1, note="")]
    for i in range(n):
        if c3k:  # C3k: cv1 1x1 c->c/2? C3: cv1 c->c_, cv2 c->c_, m: 2×Btn(c_,c_), cv3 2c_->c ; c_=c//2
            c_ = c // 2
            layers.append(dict(name=f"{name}.c3k{i}.cv1 1x1", res=res, cin=c, cout=c_, k=1, s=1, n=1, note=""))
            layers.append(dict(name=f"{name}.c3k{i}.cv2 1x1", res=res, cin=c, cout=c_, k=1, s=1, n=1, note=""))
            for j in range(2):
                layers.append(dict(name=f"{name}.c3k{i}.bn{j}a 3x3", res=res, cin=c_, cout=c_, k=3, s=1, n=1, note=""))
                layers.append(dict(name=f"{name}.c3k{i}.bn{j}b 3x3", res=res, cin=c_, cout=c_, k=3, s=1, n=1, note=""))
            layers.append(dict(name=f"{name}.c3k{i}.cv3 1x1", res=res, cin=2*c_, cout=c, k=1, s=1, n=1, note="cat"))
        else:
            layers.append(dict(name=f"{name}.bn{i}.cv1 3x3", res=res, cin=c, cout=c, k=3, s=1, n=1, note=""))
            layers.append(dict(name=f"{name}.bn{i}.cv2 3x3", res=res, cin=c, cout=c, k=3, s=1, n=1, note=""))
    layers.append(dict(name=f"{name}.cv2 1x1", res=res, cin=(2+n)*c, cout=cout, k=1, s=1, n=1, note="cat"))
    return layers, res

def sppf_official(name, res, c, n_pool=3):
    """官方 SPPF: cv1 1x1 c->c/2; n_pool×5x5 maxpool(0 MAC); cat (n_pool+1)c/2; cv2 1x1 ->c"""
    c_ = c // 2
    return [dict(name=f"{name}.cv1 1x1", res=res, cin=c, cout=c_, k=1, s=1, n=1, note=""),
            dict(name=f"{name}.pool x{n_pool}", res=res, cin=0, cout=0, k=0, s=1, n=1, note="5x5 maxpool s1, 0 MAC"),
            dict(name=f"{name}.cv2 1x1", res=res, cin=c_*(n_pool+1), cout=c, k=1, s=1, n=1, note="cat")], res

def sppf_fpga(name, res, c, n_pool=1):
    """FPGA 简化 SPPF: 1×5x5 pool + 2 路 concat (引擎 POOL5 原生 ✓)"""
    c_ = c // 2
    return [dict(name=f"{name}.cv1 1x1", res=res, cin=c, cout=c_, k=1, s=1, n=1, note=""),
            dict(name=f"{name}.pool x1", res=res, cin=0, cout=0, k=0, s=1, n=1, note="5x5 maxpool s1 引擎原生, 0 MAC"),
            dict(name=f"{name}.cv2 1x1", res=res, cin=c_*(n_pool+1), cout=c, k=1, s=1, n=1, note="cat 2 路")], res

def c2psa_official(name, res, c, n=1):
    """官方 C2PSA 近似账 (验证用): cv1 1x1 c->2c; n×PSABlock; cv2 1x1 2c->c
       PSABlock(c, attn_ratio=0.5): attn 半通道 qkv(c/2->3c/2)+proj(c/2->c/2)+2×2 attn matmul;
       ffn 另半: 1x1 c->c... 按 ultralytics PSABlock 结构近似"""
    c_ = c // 2
    layers = [dict(name=f"{name}.cv1 1x1", res=res, cin=c, cout=2*c, k=1, s=1, n=1, note="")]
    for i in range(n):
        # attention half (c_ ch): qkv 1x1 c_->3c_, proj 1x1 c_->c_, attn matmul 2×res²·res²·c_ ... 头内 dim=c_//heads
        layers.append(dict(name=f"{name}.psa{i}.qkv 1x1", res=res, cin=c_, cout=3*c_, k=1, s=1, n=1, note="attn✗"))
        layers.append(dict(name=f"{name}.psa{i}.qk@v", res=res, cin=0, cout=0, k=0, s=1, n=1,
                           note=f"matmul≈{2*res*res*res*c_/1e6:.1f}M MAC ✗引擎不支持", ))
        layers.append(dict(name=f"{name}.psa{i}.proj 1x1", res=res, cin=c_, cout=c_, k=1, s=1, n=1, note="attn✗"))
        # ffn half: 1x1 c_->2c_? 按 PSABlock: ffn = Conv(c,c*2?...) 近似 1x1 c->c (e=0.5→c_*2?)
        layers.append(dict(name=f"{name}.psa{i}.ffn1 1x1", res=res, cin=c_, cout=2*c_, k=1, s=1, n=1, note=""))
        layers.append(dict(name=f"{name}.psa{i}.ffn2 1x1", res=res, cin=2*c_, cout=c_, k=1, s=1, n=1, note=""))
    layers.append(dict(name=f"{name}.cv2 1x1", res=res, cin=2*c, cout=c, k=1, s=1, n=1, note="cat"))
    return layers, res

def detect_head(name, chs, res_list, nc=80, reg_max=1, fpga=True, end2end=True):
    """检测头. fpga=True: cv3 用普通 3x3 (ISA✓); fpga=False: 官方 DWConv 版.
       cv2: Conv(x,c2,3)+Conv(c2,c2,3)+1x1->4·reg_max ; c2=max(16, ch0//4, 4·reg_max)
       cv3: 2×(Conv 3x3)+1x1->nc ; c3=max(ch0, min(nc,100))
       end2end: 参数×2 (one2one 深拷贝), MACs 只计推理一份 (one2one)"""
    ch0 = chs[0]
    c2 = ((max(16, ch0 // 4, 4 * reg_max) + 15) // 16) * 16  # FPGA 16 对齐（引擎零 padding 拍）
    c3 = max(ch0, min(nc, 100))
    layers = []
    for i, (x, r) in enumerate(zip(chs, res_list)):
        layers.append(dict(name=f"{name}.P{i+3}.box.cv1 3x3", res=r, cin=x, cout=c2, k=3, s=1, n=1, note=""))
        layers.append(dict(name=f"{name}.P{i+3}.box.cv2 3x3", res=r, cin=c2, cout=c2, k=3, s=1, n=1, note=""))
        layers.append(dict(name=f"{name}.P{i+3}.box.out 1x1", res=r, cin=c2, cout=4*reg_max, k=1, s=1, n=1, note=f"reg_max={reg_max} 无DFL"))
        if fpga:
            layers.append(dict(name=f"{name}.P{i+3}.cls.cv1 3x3", res=r, cin=x, cout=c3, k=3, s=1, n=1, note="DWConv→普通3x3(ISA✓)"))
            layers.append(dict(name=f"{name}.P{i+3}.cls.cv2 3x3", res=r, cin=c3, cout=c3, k=3, s=1, n=1, note=""))
            layers.append(dict(name=f"{name}.P{i+3}.cls.out 1x1", res=r, cin=c3, cout=nc, k=1, s=1, n=1, note=""))
        else:
            # 官方: DWConv(x,x,3)+Conv(x,c3,1); DWConv(c3,c3,3)+Conv(c3,c3,1); 1x1->nc
            layers.append(dict(name=f"{name}.P{i+3}.cls.dw1 3x3", res=r, cin=x, cout=x, k=3, s=1, n=1, note="DW", dw=True))
            layers.append(dict(name=f"{name}.P{i+3}.cls.pw1 1x1", res=r, cin=x, cout=c3, k=1, s=1, n=1, note=""))
            layers.append(dict(name=f"{name}.P{i+3}.cls.dw2 3x3", res=r, cin=c3, cout=c3, k=3, s=1, n=1, note="DW", dw=True))
            layers.append(dict(name=f"{name}.P{i+3}.cls.pw2 1x1", res=r, cin=c3, cout=c3, k=1, s=1, n=1, note=""))
            layers.append(dict(name=f"{name}.P{i+3}.cls.out 1x1", res=r, cin=c3, cout=nc, k=1, s=1, n=1, note=""))
    return layers

# ---------------------------------------------------------------- 统计
def stats(layers, title, end2end_param_double=0):
    """返回 (总MACs, 总params, 特征图字节, markdown行). end2end_param_double: 检测头起始下标(其参数×2)"""
    tot_m = tot_p = tot_f = 0
    rows = []
    for i, l in enumerate(layers):
        if l["k"] == 0:   # pool/matmul 说明行
            rows.append(f"| {l['name']} | {l['res']}² | — | — | — | 0 | 0 | {l['note']} |")
            continue
        m = l["res"]**2 * l["cin"] * l["cout"] * l["k"]**2
        p = l["cin"] * l["cout"] * l["k"]**2
        if l.get("dw"):  # depthwise: cin×1×k²
            m = l["res"]**2 * l["cin"] * 9; p = l["cin"] * 9
        if end2end_param_double and i >= end2end_param_double:
            p *= 2
        tot_m += m; tot_p += p
        tot_f += l["res"]**2 * l["cout"] * 2  # int16 特征图字节
        rows.append(f"| {l['name']} | {l['res']}² | {l['cin']} | {l['cout']} | {l['k']}×{l['k']} | {m/1e6:.2f} | {p/1e3:.1f}K | {l['note']} |")
    return tot_m, tot_p, tot_f, rows

def md_table(title, rows, tm, tp, tf):
    out = [f"\n### {title}", "",
           "| 层 | 分辨率 | Cin | Cout | k | MACs(M) | 参数 | 备注 |",
           "|---|---:|---:|---:|---:|---:|---:|---|"]
    out += rows
    out.append(f"| **Σ** | | | | | **{tm/1e6:.1f}** | **{tp/1e6:.3f}M** | 特征图 {tf/1e6:.2f}MB |")
    out.append(f"\n> 总 MACs = **{tm/1e6:.1f}M** ({2*tm/1e9:.2f} GFLOPs) · 参数 = **{tp/1e6:.3f}M** ({tp/1e6:.2f}MB int8) · 特征图总字节 = {tf/1e6:.2f}MB")
    return "\n".join(out)

# ================================================================ 1) 官方 yolo26m 复现验证
def official_26m(res0=640):
    W = [64, 128, 256, 512, 512]   # 官方 width 1.0, max_channels 512
    L = []
    l, r = conv("L0 Conv 3x3 s2", res0, 3, W[0], 3, 2); L += l
    l, r = conv("L1 Conv 3x3 s2", r, W[0], W[1], 3, 2); L += l
    l, r = c3k2_official("L2 C3k2", r, W[1], W[2], e=0.25, c3k=False); L += l
    l, r = conv("L3 Conv 3x3 s2", r, W[2], W[2], 3, 2); L += l
    l, r = c3k2_official("L4 C3k2", r, W[2], W[3], e=0.25, c3k=False); L += l
    l, r = conv("L5 Conv 3x3 s2", r, W[3], W[3], 3, 2); L += l
    l, r = c3k2_official("L6 C3k2 c3k", r, W[3], W[3], e=0.5, c3k=True); L += l
    l, r = conv("L7 Conv 3x3 s2", r, W[3], W[4], 3, 2); L += l
    l, r = c3k2_official("L8 C3k2 c3k", r, W[4], W[4], e=0.5, c3k=True); L += l
    l, r = sppf_official("L9 SPPF n3", r, W[4], 3); L += l
    l, r = c2psa_official("L10 C2PSA", r, W[4]); L += l
    r5 = r  # 3² @96 / 20² @640
    # head
    L.append(dict(name="L11 upsample", res=r*2, cin=0, cout=0, k=0, s=1, n=1, note="nearest ×2, 0 MAC")); r *= 2
    L.append(dict(name="L12 concat(L6)", res=r, cin=0, cout=0, k=0, s=1, n=1, note=f"{W[4]}+{W[3]}"))
    l, r = c3k2_official("L13 C3k2 c3k", r, W[4]+W[3], W[3], e=0.5, c3k=True); L += l
    L.append(dict(name="L14 upsample", res=r*2, cin=0, cout=0, k=0, s=1, n=1, note="nearest ×2")); r *= 2
    L.append(dict(name="L15 concat(L4)", res=r, cin=0, cout=0, k=0, s=1, n=1, note=f"{W[3]}+{W[3]}"))
    l, r = c3k2_official("L16 C3k2 c3k", r, W[3]+W[3], W[2], e=0.5, c3k=True); L += l
    r_p3 = r
    l, r = conv("L17 Conv 3x3 s2", r, W[2], W[2], 3, 2); L += l
    L.append(dict(name="L18 concat(L13)", res=r, cin=0, cout=0, k=0, s=1, n=1, note=f"{W[2]}+{W[3]}"))
    l, r = c3k2_official("L19 C3k2 c3k", r, W[2]+W[3], W[3], e=0.5, c3k=True); L += l
    r_p4 = r
    l, r = conv("L20 Conv 3x3 s2", r, W[3], W[3], 3, 2); L += l
    L.append(dict(name="L21 concat(L10)", res=r, cin=0, cout=0, k=0, s=1, n=1, note=f"{W[3]}+{W[4]}"))
    l, r = c3k2_official("L22 C3k2 c3k+attn", r, W[3]+W[4], W[4], e=0.5, c3k=True); L += l  # attn 账并入块内近似
    r_p5 = r
    head_start = len(L)
    L += detect_head("Detect", [W[2], W[3], W[4]], [r_p3, r_p4, r_p5], fpga=False, end2end=True)
    return L, head_start

print("=" * 100)
L640, hs = official_26m(640)
tm, tp, tf, rows = stats(L640, "官方 26m @640²", end2end_param_double=hs)
print(md_table("官方 yolo26m @640² (验证锚: 37.7G MACs / 21.896M params)", rows, tm, tp, tf))
print(f"\n>>> 验证: 脚本 {tm/1e9:.2f}G MACs vs 官方 37.7G ; 脚本 {tp/1e6:.3f}M params vs 官方 21.896M")

L96, hs96 = official_26m(96)
tm96, tp96, tf96, rows96 = stats(L96, "官方 26m @96²", end2end_param_double=hs96)
print(md_table("官方 yolo26m @96² (引擎输入口径)", rows96, tm96, tp96, tf96))

# ================================================================ 2) FPGA 重构版 @96²
# 设计规则: ① 全 32 倍数通道 → C3 e=0.5 隐藏通道必为 16 倍数 (MAC 阵列零 padding 拍)
#           ② C2PSA → C3(同宽瓶颈堆叠); ③ C3k2(c3k/attn) → C3(全 1x1+3x3+ADD)
#           ④ SPPF n=3→n=1 (2 路 concat); ⑤ cv3 DWConv → 普通 3x3; ⑥ SiLU→ReLU(0 MAC 影响)
W_F = [32, 64, 128, 288, 384]   # FPGA 宽度表（定稿：区间中段 403.3M MACs，见 SPEC §宽度表）

def c3_fpga(name, res, cin, cout, e=0.5, n=1, note=""):
    """FPGA 块 = 官方 C3 (ISA 全合规): cv1 1x1 c1->c_; cv2 1x1 c1->c_;
       n×Bottleneck(c_,c_)=2×3x3(+ADD); cv3 1x1 2c_->cout"""
    c_ = int(cout * e)
    assert c_ % 16 == 0 and cin % 16 == 0, f"{name}: 通道未 16 对齐 cin={cin} c_={c_}"
    layers = [dict(name=f"{name}.cv1 1x1", res=res, cin=cin, cout=c_, k=1, s=1, n=1, note=note),
              dict(name=f"{name}.cv2 1x1", res=res, cin=cin, cout=c_, k=1, s=1, n=1, note="")]
    for i in range(n):
        layers.append(dict(name=f"{name}.bn{i}.cv1 3x3", res=res, cin=c_, cout=c_, k=3, s=1, n=1, note="+ADD"))
        layers.append(dict(name=f"{name}.bn{i}.cv2 3x3", res=res, cin=c_, cout=c_, k=3, s=1, n=1, note=""))
    layers.append(dict(name=f"{name}.cv3 1x1", res=res, cin=2*c_, cout=cout, k=1, s=1, n=1, note="cat"))
    return layers, res

def fpga_26m(res0=96, W=None):
    W = W or W_F
    L = []
    l, r = conv("L0 Conv 3x3 s2", res0, 3, W[0], 3, 2, note="P1"); L += l
    l, r = conv("L1 Conv 3x3 s2", r, W[0], W[1], 3, 2, note="P2"); L += l
    l, r = c3_fpga("L2 C3", r, W[1], W[2]); L += l
    l, r = conv("L3 Conv 3x3 s2", r, W[2], W[2], 3, 2, note="P3"); L += l
    l, r = c3_fpga("L4 C3", r, W[2], W[3]); L += l
    l, r = conv("L5 Conv 3x3 s2", r, W[3], W[3], 3, 2, note="P4"); L += l
    l, r = c3_fpga("L6 C3", r, W[3], W[3]); L += l
    l, r = conv("L7 Conv 3x3 s2", r, W[3], W[4], 3, 2, note="P5"); L += l
    l, r = c3_fpga("L8 C3", r, W[4], W[4]); L += l
    l, r = sppf_fpga("L9 SPPF-F n1", r, W[4], 1); L += l
    l, r = c3_fpga("L10 C3 (←C2PSA)", r, W[4], W[4], note="注意力替换"); L += l
    # head
    L.append(dict(name="L11 upsample", res=r*2, cin=0, cout=0, k=0, s=1, n=1, note="nearest ×2 引擎 M_UPS ✓")); r *= 2
    L.append(dict(name="L12 concat(L6)", res=r, cin=0, cout=0, k=0, s=1, n=1, note=f"{W[4]}+{W[3]} DDR 拼接"))
    l, r = c3_fpga("L13 C3", r, W[4]+W[3], W[3]); L += l
    L.append(dict(name="L14 upsample", res=r*2, cin=0, cout=0, k=0, s=1, n=1, note="nearest ×2")); r *= 2
    L.append(dict(name="L15 concat(L4)", res=r, cin=0, cout=0, k=0, s=1, n=1, note=f"{W[3]}+{W[3]}"))
    l, r = c3_fpga("L16 C3 →P3", r, W[3]+W[3], W[2]); L += l
    r_p3 = r
    l, r = conv("L17 Conv 3x3 s2", r, W[2], W[2], 3, 2); L += l
    L.append(dict(name="L18 concat(L13)", res=r, cin=0, cout=0, k=0, s=1, n=1, note=f"{W[2]}+{W[3]}"))
    l, r = c3_fpga("L19 C3 →P4", r, W[2]+W[3], W[3]); L += l
    r_p4 = r
    l, r = conv("L20 Conv 3x3 s2", r, W[3], W[3], 3, 2); L += l
    L.append(dict(name="L21 concat(L10)", res=r, cin=0, cout=0, k=0, s=1, n=1, note=f"{W[3]}+{W[4]}"))
    l, r = c3_fpga("L22 C3 →P5 (←attn)", r, W[3]+W[4], W[4], note="attn 移除"); L += l
    r_p5 = r
    head_start = len(L)
    L += detect_head("Detect", [W[2], W[3], W[4]], [r_p3, r_p4, r_p5], fpga=True, end2end=True)
    return L, head_start

Lf, hsf = fpga_26m(96)
tmf, tpf, tff, rowsf = stats(Lf, "FPGA 重构版 @96²", end2end_param_double=hsf)
print(md_table("FPGA 重构版 @96² (逐层)", rowsf, tmf, tpf, tff))
print(f"\n>>> FPGA 版: {tmf/1e6:.1f}M MACs (目标 350~450M) | {tpf/1e6:.3f}M params | 特征图 {tff/1e6:.2f}MB")

# ================================================================ 3) fps 投影 (标定模型, 勿改公式)
# 基线锚: yolo26m 板上版 1.14G MACs / 31MB / 特征图字节 tf_base → mac 60.15 LDW 34.7 RMW 31.7
MAC0, W0 = 1140.0, 31.0          # 基线 MACs(M) / 权重 MB
tf_base = None                    # 由引擎实测 RMW 反推口径: 直接用特征图字节比
r_mac = tmf/1e6 / MAC0
r_ldw = tpf/1e6 / W0
# 特征图字节比: FPGA vs 官方 26m@96² 的 tf 比 × (官方 802M vs 板上 1.14G 的结构差) ——
# 板上版特征图字节无直接数据, 用 MACs 比与官方 tf 比的几何近似: r_rmw = tf比(FPGA/官方@96²) × (802.4/1140)
r_rmw = (tff/tf96) * (tm96/1e6/MAC0)
mac_new  = 60.15 * r_mac
ldw_new  = 34.7  * r_ldw
rmw_new  = 31.7  * r_rmw
FILL, NE = 43.7, 28.7
frame = mac_new + FILL + ldw_new + rmw_new + NE
print(f"\n>>> fps 投影输入: r_mac={r_mac:.3f} r_ldw={r_ldw:.3f} r_rmw={r_rmw:.3f}")
print(f"    mac={mac_new:.1f}ms LDW={ldw_new:.1f}ms RMW={rmw_new:.1f}ms | K325T 帧={frame:.1f}ms fps={1000/frame:.2f} (util 27% 档)")
frame40 = mac_new/0.40 + NE
print(f"    util 40% 档: 帧={frame40:.1f}ms fps={1000/frame40:.2f}")
# 4×A35T: MAC beat ×(385/90)/2 = ×2.139, 其余项 L5a 口径近似 (LDW≈0, RMW 同比, NE_A=60)
macA = mac_new * (385/90) / 2
frameA = macA + rmw_new + 24.0*r_rmw + 15.04*r_rmw + 60
print(f"    A35T: MAC beat={macA:.1f}ms 帧={frameA:.1f}ms fps0={1000/frameA:.2f} | 4×A35T={4000/frameA:.1f}fps")
