import re, sys
txt = open('p8_accept_out.txt', errors='ignore').read()
blk = txt.split('JOBTOT_BEGIN')[1].split('JOBTOT_END')[0]
vals = [int(m, 16) for m in re.findall(r'(?m)^([0-9A-Fa-f]{8})\s*$', blk)]
print('words:', len(vals))
order = sorted(range(len(vals)), key=lambda j: -vals[j])
print('top10 slow jobs (jid: clk, ms@75MHz):')
for j in order[:10]:
    print('  job%3d: %9d clk = %7.2f ms' % (j, vals[j], vals[j]/75000.0))
print('sum all %d jobs: %d clk = %.2f ms' % (len(vals), sum(vals), sum(vals)/75000.0))
