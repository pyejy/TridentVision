import re
txt = open('p8_accept_out.txt', errors='ignore').read()
blk = txt.split('JOBTOT_BEGIN')[1].split('JOBTOT_END')[0]
vals = [int(m, 16) for m in re.findall(r'(?m)^([0-9A-Fa-f]{8})\s*$', blk)]
assert len(vals) == 139
MS = 75000.0
groups = [
    ('Backbone L0-L8 (conv+c3k2)', 0, 48),
    ('SPPF L9 (cv1+pool*3+cv2+add)', 49, 54),
    ('C2PSA L10 (cv1+PSA+cv2)', 55, 64),
    ('Neck (ups+L13+L16+L17+L19+L20+L22)', 65, 114),
    ('Head L23 (3x8)', 115, 138),
]
tot = sum(vals)
print('== 模块分组（P8 实测 JOBTOT, ms@75MHz, 引擎段 %.1fms）==' % (tot/MS))
for name, a, b in groups:
    s = sum(vals[a:b+1])
    print('  %-40s jid %3d-%3d: %10d clk = %7.2f ms (%4.1f%%)' % (name, a, b, s, s/MS, 100.0*s/tot))
print()
sub = [
    ('SPPF: cv1', 49), ('SPPF: pool1', 50), ('SPPF: pool2', 51), ('SPPF: pool3', 52),
    ('SPPF: cv2', 53), ('SPPF: add', 54),
    ('C2PSA: cv1', 55), ('C2PSA: qkv', 56), ('C2PSA: pe_full', 57), ('C2PSA: attn(peadd)', 58),
    ('C2PSA: proj', 59), ('C2PSA: add_attn', 60), ('C2PSA: ffn.0', 61), ('C2PSA: ffn.1', 62),
    ('C2PSA: add_ffn', 63), ('C2PSA: cv2', 64),
    ('Neck: ups11', 65), ('Neck: L13 c3k2 (66-76)', None), ('Neck: ups14', 77),
    ('Neck: L16 c3k2 (78-88)', None), ('Neck: L17 conv', 89), ('Neck: L19 c3k2 (90-100)', None),
    ('Neck: L20 conv', 101), ('Neck: L22 c3k2+PSA (102-114)', None),
    ('Neck: L22 内 PSA 块 (106-113)', None),
]
print('== 细目 ==')
for item in sub:
    name, j = item
    if j is not None:
        print('  %-36s jid %3d: %9d clk = %6.2f ms (%4.1f%%)' % (name, j, vals[j], vals[j]/MS, 100.0*vals[j]/tot))
rng = {'Neck: L13 c3k2 (66-76)': (66,76), 'Neck: L16 c3k2 (78-88)': (78,88),
       'Neck: L19 c3k2 (90-100)': (90,100), 'Neck: L22 c3k2+PSA (102-114)': (102,114),
       'Neck: L22 内 PSA 块 (106-113)': (106,113)}
for name,(a,b) in rng.items():
    s = sum(vals[a:b+1])
    print('  %-36s jid %3d-%3d: %9d clk = %6.2f ms (%4.1f%%)' % (name, a, b, s, s/MS, 100.0*s/tot))
