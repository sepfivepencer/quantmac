"""Reconcile the Swift simulations using dollar returns, without importing Swift code."""
import csv
import hashlib
from itertools import groupby
import json
import math
import random
import sqlite3
import statistics
import sys
from pathlib import Path

source, out = map(Path, sys.argv[1:3])
if not __debug__:
    sys.exit("Run verification without -O so assertions are enabled.")
db = sqlite3.connect(source.resolve().as_uri()+"?mode=ro", uri=True)
summary = list(csv.DictReader((out / "summary.csv").open()))
report = ["# 独立复核", "", "行情文件 SHA-256 为 " + hashlib.sha256(source.read_bytes()).hexdigest(),
          "", "Swift 按复权份额记账。独立 Python 程序按隔夜及日内收益率滚动资产，使用前一日收盘判断均线。下表是 2011–2025 年逐日资产与回撤的最大绝对差。", "",
          "|标的|日数|策略数|最大资产差（美元）|最大回撤差（比例）|", "|---|---:|---:|---:|---:|"]
periods = {
    "2011–2025": ("2011","2026"),
    "开发 2011–18": ("2011","2019"),
    "验证 2019–22": ("2019","2023"),
    "测试 2023–25": ("2023","2026"),
    "2026 至最新": ("2026","9999"),
    "危机 2008–09": ("2008","2010")
}
rules = ["hold","monthly","trend","faber","momentum","reversal","online"]


def signals(bars):
    """Build a schedule at each close. The signal at j trades at open j+1."""
    close = [b["adj"] for b in bars]
    opens = [b["adj"]*(b["open"]/b["close"]) for b in bars]
    months = []
    above = up = dip = False
    weights = [0.]*5
    targets = [{}]
    features = {}
    for j,b in enumerate(bars[:-1]):
        if b["date"][:7]!=bars[j+1]["date"][:7]:
            months.append(close[j])
            above = len(months)>=10 and close[j]>statistics.fmean(months[-10:])
            up = len(months)>=13 and close[j]>months[-13]
        if j>=19:
            mean = statistics.fmean(close[j-19:j+1])
            if close[j]>=mean:
                dip=False
            elif close[j]<=.95*mean:
                dip=True
        learn=False
        if j>=60:
            features[j] = [1.]+[max(-2,min(2,15*(close[j]/close[j-k]-1))) for k in (1,5,20,60)]
        if j>=62 and bars[j+1]["date"]>="2010":
            def probability(vec):
                return 1/(1+math.exp(-sum(w*x for w,x in zip(weights,vec))))
            prior = features[j-2]
            residual = int(opens[j]>opens[j-1] and not math.isclose(opens[j],opens[j-1],rel_tol=1e-12))-probability(prior)
            weights = [w+.025*residual*x for w,x in zip(weights,prior)]
            learn=probability(features[j])>.55
        targets.append(dict(hold=True,monthly=True,
                            trend=j>=199 and close[j]>statistics.fmean(close[j-199:j+1]),
                            faber=above,momentum=up,reversal=dip,online=learn))
    return targets


checked = 0
for symbol, blob in db.execute("select symbol,bars from market order by symbol"):
    bars = json.loads(blob)
    data = list(csv.DictReader((out / (symbol+"-equity.csv")).open()))
    orders = list(csv.DictReader((out / (symbol+"-orders.csv")).open()))
    targets = signals(bars)
    max_error = dd_error = 0
    for period,(begin,end) in periods.items():
        selected = [i for i,b in enumerate(bars) if begin<=b["date"]<end]
        months = len({bars[i]["date"][:7] for i in selected})
        years = len(selected)/252 if begin=="2026" else months/12
        if begin=="2011" and end=="2026":
            assert len(selected)==len(data)
        for name in rules:
            if begin=="2008" and name in ("momentum","online"):
                continue
            stock, cash, peak, past = 0.,10000.,10000.,10000.
            fees = 0.
            trades, profits, dds = [], [], []
            for k,i in enumerate(selected):
                b,p=bars[i],bars[i-1]
                date=b["date"]
                stock *= (b["adj"]/p["adj"])*(b["open"]/b["close"])
                decision = "preset" if name in ("hold","monthly") else p["date"]
                if not targets[i][name]:
                    if stock:
                        trades.append((date,"SELL",decision))
                        fees += stock*.0005
                        cash += stock*(1-.0005)
                        stock=0.
                elif name!="monthly" or k==0 or date[:7]!=p["date"][:7]:
                    spend=min(10000/months,cash) if name=="monthly" else cash
                    if spend>1e-7:
                        trades.append((date,"BUY",decision))
                        fees += spend - spend/1.0005
                        stock += spend/1.0005
                        cash -= spend
                stock *= b["close"]/b["open"]
                nav=stock+cash
                profits.append(nav/past-1)
                peak=max(peak,nav)
                dds.append(nav/peak-1)
                past=nav
                if period=="2011–2025":
                    row=data[k]
                    assert row["date"]==date
                    max_error=max(max_error,abs(nav-float(row[name])))
                    dd_error=max(dd_error,abs(dds[-1]-float(row[name+"_drawdown"])))
            if period=="2011–2025":
                fills=[(r["date"],r["side"],r["signal_close"]) for r in orders if r["strategy"]==name]
                assert fills == trades, (symbol,name, len(fills), len(trades), sorted(set(fills)^set(trades))[:5])
                if symbol=="SPY":
                    if name=="hold":
                        spy={}
                    spy[name]=[math.prod(1+profits[k] for k in group)
                               for year,group in groupby(range(len(data)),key=lambda k:data[k]["date"][:4])]
            sr=next(r for r in summary if r["period"]==period and r["symbol"]==symbol and r["strategy"]==name)
            sd=statistics.stdev(profits)
            expected_values=dict(final=nav,cagr=(nav/10000)**(1/years)-1,fees=fees,orders=len(trades),drawdown=min(dds))
            if sd:
                expected_values["sharpe"]=statistics.mean(profits)/sd*math.sqrt(252)
            else:
                assert sr["sharpe"]==""
            for field,expected in expected_values.items():
                assert abs(float(sr[field])-expected)<1e-6, (period,symbol,name,field,expected,sr[field])
            checked+=1
    assert max_error<1e-6 and dd_error<1e-9
    report.append(f"|{symbol}|{len(data)}|{len(rules)}|{max_error:.3g}|{dd_error:.3g}|")
    if symbol=="SPY":
        ends={b['date'][:4]:b['adj'] for b in bars}
        actual=[(ends[str(y)]/ends[str(y-1)]-1)*100 for y in range(2011,2026)]
        # Percentage values rounded to two decimals, totalrealreturns.com/n/SPY
        ref=[1.89,15.99,32.31,13.46,1.23,12.00,21.71,-4.57,31.22,18.33,28.73,-18.18,26.18,24.89,17.72]
        assert max(abs(a-b) for a,b in zip(actual,ref))<.011
db.close()
assert checked==len(summary)==240
report+=["",f"六个区间共 {checked} 组汇总。全部核对期末资产、费用、年化收益、订单数、最大回撤和夏普。十五年主区间另核对每笔信号与成交日期、方向，以及每天的账户价值和回撤。历史行情来自同一份快照。"]
rng = random.Random(20261226)
deltas = []
for _ in range(10000):
    blocks=rng.choices(range(15),k=15)
    def growth(strategy):
        return math.prod(spy[strategy][i] for i in blocks)**(1/15)-1
    deltas.append((growth("trend")-growth("hold"))*100)
deltas.sort()
report+=["","SPY 各完整年度的复权收盘收益已与 [Total Real Returns](https://totalrealreturns.com/n/SPY) 公布的年度总收益对照，误差阈值 0.011 个百分点。双方可能使用相同的底层数据，不能由此证明每个报价均准确。年度收益从上年末收盘开始，实验从首日开盘开始。",
         "", "## 年度分块重抽样", "",
         f"按相同年份成对抽取 SPY 持有与均线已实现的年度增长倍数，每次带放回抽 15 年，共 10,000 次。均线减持有的年化收益差，中间 95% 落在 {deltas[250]:.2f} 到 {deltas[9749]:.2f} 个百分点之间。随机种子为 20261226。",
         "", "这项检查只反映对所选历史年份的敏感程度。年份很少，打乱顺序会破坏跨年依赖，也没有重建均线信号。结果不能当作未来收益的概率或置信承诺。",""]
(out/"Verification.md").write_text("\n".join(report))
print("\n".join(report[6:14]), "Validated:", checked)
