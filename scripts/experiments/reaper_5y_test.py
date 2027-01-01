"""5 nam: luat dung lai tu Gold Reaper, theo nam / chien luoc / seed / chi phi."""
import sys; sys.path.insert(0, 'scripts/experiments')
import numpy as np
from reaper_rules_test import run, st, d, ONE, REL
Y = d.index.year.to_numpy(); N = ['S1', 'S2', 'S3', 'S4', 'S5', 'S6', 'S7']
def rep(t, o, det=False):
    r = np.concatenate([o[n][0] for n in N]); b = np.concatenate([o[n][1] for n in N]); i = np.argsort(b, kind='stable'); r, b = r[i], b[i]
    e = np.cumsum(r); dd = (np.maximum.accumulate(np.maximum(e, 0))-e).max()
    print(f"{t:<34}{st(r)} DD {dd:.0f} TB {r.mean():+.2f}+-{r.std()/len(r)**.5:.2f} | " + ' '.join(f"{y%100}:{r[Y[b]==y].sum():+.0f}" for y in range(2020, 2026)), flush=True)
    if det:
        for n in N: print('      ', n, st(o[n][0]), ' '.join(f"{y%100}:{o[n][0][Y[o[n][1]]==y].sum():+.0f}" for y in range(2020, 2026)))
part = sys.argv[1]
if part == 'a':
    rep('goc, BE4', run(ONE, .26, 1, 4., 0., 0.), True)
    for be in (2., 3.): rep(f'goc, BE{be:.0f}', run(ONE, .26, 1, be, 0., 0.))
    rep('theo %, BE4', run(REL, .26, 1, 4., 0., 0.), True)
if part == 'b':
    for s in (2, 3, 4): rep(f'theo %, seed {s} BE3', run(REL, .26, s, 3., 0., 0.))
    for sl in (.03, .06, .1): rep(f'theo %, truot {sl:.0%} do dai nen', run(REL, .26, 1, 3., 0., 0., slip=sl))
    rep('chi phi .5 + truot 6%', run(REL, .5, 1, 3., 0., 0., slip=.06))
if part == 'c':
    rep('thu tu OLHC thuan', run(REL, .26, 1, 3., 0., 0., order=1)); rep('thu tu nguoc (bi quan)', run(REL, .26, 1, 3., 0., 0., order=2))
    rep('trail S2-4 10/7', run(REL, .26, 1, 3., 10., 7.)); rep('KHONG dong khi dao', run(REL, .26, 1, 3., 0., 0., rev=False)); rep('M=300', run(REL, .26, 1, 3., 0., 0., M=300))
