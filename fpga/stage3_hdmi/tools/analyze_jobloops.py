# -*- coding: utf-8 -*-
# 解析 dump_jobloops 输出 → 每 job 耗时排名
vals_hex = """
4E70 14 6 1 3 3 1 3 3 1 1 2 10 17D3 2234 4B3
107D 1081 130 1082 107E 12F 4B3 9A7
6270 12885 22F6 4E3 1141 113B 98 113E
1139 98 4DF 9ED 37A7 6FB1 E3D 1D5
654 655 27 64D 65A 26 1D7 3B2
12C7 723 56 55 55 1C17 98 E3D
754 6428 155 3AA 4C 74F 720 4C
E4E E2 498A 4E5 1137 113A 98 1148
EC2 98 4E5 9E7 37AB 388 7FA7 4B4
107E 107E 12F 107B 107B 130 4B0 999
3000 4A8A 37AF 4E4 113C 1137 98 113B
1141 98 4E3 9EC 37AB 6FB2 1C2B C91
CAF 4C 753 6424 154 3AC 4D 754
723 4C 153F 3F8F 1081 AD FBAA 2248
FBB3 2238 AB7 21DA 46B 30 10C6A 12B8
441C 9C2 30D C80 19D 11 6429 71F
1922 3AC 125
""".split()
assert len(vals_hex) == 139, len(vals_hex)
v = [int(x, 16) for x in vals_hex]

US_PER_ITER = 4.08  # 双采样校准
total = sum(v)
print(f"总迭代 {total:,} ≈ {total*US_PER_ITER/1e6:.2f}s/帧（实测周期 ~3.0s，其余=后处理+画框）\n")
rank = sorted(enumerate(v), key=lambda kv: -kv[1])
print(f"{'job':>4} {'迭代':>8} {'耗时ms':>8} {'累计占比':>8}")
cum = 0
for jid, t in rank[:25]:
    cum += t
    print(f"{jid:>4} {t:>8,} {t*US_PER_ITER/1e3:>8.1f} {cum/total:>8.1%}")
print(f"\n top5  占比 {sum(t for _, t in rank[:5])/total:.1%}")
print(f" top10 占比 {sum(t for _, t in rank[:10])/total:.1%}")
print(f" top20 占比 {sum(t for _, t in rank[:20])/total:.1%}")
print(f" 迭代<100 的 job 数 {sum(1 for t in v if t < 100)}（≈瞬时完成）")
