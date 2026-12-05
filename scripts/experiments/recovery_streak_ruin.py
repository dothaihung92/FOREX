"""Von $100k: sau bao nhieu lenh thua lien tiep thi chay (recovery sizing, TP5/SL5), theo lot toi da."""
import numpy as np, math
WIN=100*4.825; LOSS=100*5.175; STEP=0.01; LEV=500; PX=4000.0; CAP0=100000.0
PL=0.508; TRADES=1097  # ~5 nam, ty le thua thuc te ~50.8%
def streak_table(maxlot, mode):
    lots=STEP; cum=0.0; rows=[]
    for k in range(1,60):
        lot=min(lots,maxlot) if maxlot else lots
        if lot*100*PX/LEV > CAP0-cum: return rows,('margin',k)
        cum+=lot*LOSS
        rows.append((k,lot,cum))
        if cum>=CAP0: return rows,('ruin',k)
        lots=math.ceil((cum+STEP*WIN)/WIN/STEP)*STEP
    return rows,('none',60)
def p_streak(k,n=TRADES,p=PL):  # xap xi xac suat co chuoi >=k thua trong n lenh
    return 1-math.exp(-n*(1-p)*p**k)
for ml in (None,5.0,2.0,1.0,0.5):
    rows,(why,k)=streak_table(ml,'rec')
    print(f"\n== lot toi da {ml or 'khong gioi han'}: {why} o lenh thua lien tiep thu {k} ==")
    for kk,lot,cum in rows[:min(len(rows),20)]:
        print(f"  thua #{kk:>2}: lot {lot:6.2f}  lo tich luy ${cum:>10,.0f} ({100*cum/CAP0:5.1f}% von)  xs chuoi>={kk}/5nam ~{100*p_streak(kk):5.1f}%")
