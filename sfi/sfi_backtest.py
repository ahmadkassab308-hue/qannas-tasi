"""SFI backtester - same logic as sfi_strategy.pine.
Usage: python3 sfi_backtest.py data.csv [--no-short]
CSV columns: time,open,high,low,close,volume (oldest first).
Writes sfi_trades.csv next to the input file and prints a summary.
"""
import sys, csv, math
from pathlib import Path

P = dict(n=20, L=30, tol=0.5, m=1.5, N=3.0, yieldS=1.3, minLoad=1.0,
         stopMult=1.5, rr=2.0, maxBars=15, hardK=1.8, fee=0.001)

def sma(a, i, n):
    w = a[i-n+1:i+1]
    return None if i < n-1 or any(x is None for x in w) else sum(w)/n

def run(rows, short=True, p=P):
    c=[r['close'] for r in rows]; h=[r['high'] for r in rows]
    l=[r['low'] for r in rows]; v=[r['volume'] for r in rows]
    n, L = p['n'], p['L']
    dC=[None]+[abs(c[i]-c[i-1]) for i in range(1,len(c))]
    E=[None]*len(c); ema=None; k_alpha=2/6
    refR=refS=None; DR=DS=0.0
    pos=None; trades=[]
    for i in range(len(c)):
        el=sma(dC,i,n); va=sma(v,i,n)
        if el is None or not va or i < L: continue
        load=v[i]/va; strain=dC[i]/max(el,1e-12)
        E[i]=load/max(strain,0.1)
        ema=E[i] if ema is None else ema+k_alpha*(E[i]-ema)
        eb=sma(E,i,n); K=ema/eb if eb else 1.0
        R=max(h[i-L:i]); S=min(l[i-L:i]); tol=p['tol']*el
        if refR is None or abs(R-refR)>tol: refR, DR = R, 0.0
        if refS is None or abs(S-refS)>tol: refS, DS = S, 0.0
        # manage open trade (intrabar stop/target first, then close-based exits)
        if pos:
            d=pos['dir']; hit=None
            if d==1:
                if l[i]<=pos['stop']: hit=(pos['stop'],'وقف')
                elif h[i]>=pos['tp']: hit=(pos['tp'],'هدف')
            else:
                if h[i]>=pos['stop']: hit=(pos['stop'],'وقف')
                elif l[i]<=pos['tp']: hit=(pos['tp'],'هدف')
            age=i-pos['i']
            if not hit and age>=p['maxBars']: hit=(c[i],'زمني')
            if not hit and K>=p['hardK'] and age>=2: hit=(c[i],'تصلب')
            if hit:
                ret=d*(hit[0]-pos['px'])/pos['px']-2*p['fee']
                rmult=d*(hit[0]-pos['px'])/pos['risk']
                trades.append(dict(entry_time=rows[pos['i']]['time'], side='شراء' if d==1 else 'بيع',
                    entry=round(pos['px'],4), stop=round(pos['stop'],4), target=round(pos['tp'],4),
                    exit_time=rows[i]['time'], exit=round(hit[0],4), reason=hit[1],
                    ret_pct=round(ret*100,2), R=round(rmult,2), damage=round(pos['D'],2)))
                pos=None
        touchR = h[i]>=refR-tol and c[i]<refR
        touchS = l[i]<=refS+tol and c[i]>refS
        if touchR: DR += load**p['m']/p['N']
        if touchS: DS += load**p['m']/p['N']
        if pos: continue
        if DR>=1 and c[i]>refR and strain>=p['yieldS'] and load>=p['minLoad']:
            st=refR-p['stopMult']*el; rk=c[i]-st
            pos=dict(dir=1,px=c[i],stop=st,tp=c[i]+p['rr']*rk,risk=rk,i=i,D=DR)
        elif short and DS>=1 and c[i]<refS and strain>=p['yieldS'] and load>=p['minLoad']:
            st=refS+p['stopMult']*el; rk=st-c[i]
            pos=dict(dir=-1,px=c[i],stop=st,tp=c[i]-p['rr']*rk,risk=rk,i=i,D=DS)
    return trades

def summary(tr):
    if not tr: return "لا توجد صفقات"
    w=[t for t in tr if t['ret_pct']>0]; eq=1.0; peak=1.0; dd=0.0
    for t in tr:
        eq*=1+t['ret_pct']/100; peak=max(peak,eq); dd=max(dd,1-eq/peak)
    gp=sum(t['ret_pct'] for t in w); gl=-sum(t['ret_pct'] for t in tr if t['ret_pct']<=0)
    return (f"عدد الصفقات {len(tr)} | نسبة النجاح {100*len(w)/len(tr):.1f}% | "
            f"متوسط R {sum(t['R'] for t in tr)/len(tr):.2f} | معامل الربح "
            f"{(gp/gl if gl else float('inf')):.2f} | العائد المركب {100*(eq-1):.1f}% | "
            f"أقصى تراجع {100*dd:.1f}%")

if __name__ == '__main__':
    f=Path(sys.argv[1]); rows=[]
    with open(f) as fh:
        for r in csv.DictReader(fh):
            rows.append({k:(r[k] if k=='time' else float(r[k])) for k in ['time','open','high','low','close','volume']})
    tr=run(rows, short='--no-short' not in sys.argv)
    out=f.with_name('sfi_trades.csv')
    if tr:
        with open(out,'w',newline='',encoding='utf-8-sig') as fh:
            wr=csv.DictWriter(fh, fieldnames=list(tr[0])); wr.writeheader(); wr.writerows(tr)
    print(summary(tr)); print('السجل:', out)
