"""Second path: recompute headline figures from the CSVs without any function in nov17_split_check.R."""
import csv, math, datetime as dt, json, os
P = os.environ["FO_ROOT"]
g = {r["espn_id"]: r for r in csv.DictReader(open("docs/research/nov17/games.csv"))}
s = list(csv.DictReader(open(P + "/backtest_515/bt/scored_games.csv")))
L = lambda p, y: -math.log(p if y else 1 - p); mean = lambda v: sum(v) / len(v)
b = {(w, l): [] for w in "WB" for l in (0, 1)}
for r in s:
    q = g.get(r["game_id"])
    if q:
        l = int(q["late"] == "TRUE"); y = int(r["y"]); assert y == int(q["y"])
        b["W", l].append(L(float(q["p"]), y)); b["B", l].append(L(float(r["pB"]), y))
m = {k: mean(v) for k, v in b.items()}
dW, dB = m["W", 1] - m["W", 0], m["B", 1] - m["B", 0]
X = [(dt.date.fromisoformat(r["day"]) - dt.date(2026, 10, 20)).days / 30 for r in s]; Y = [L(float(r["pB"]), int(r["y"])) for r in s]
tr = sum((x - mean(X)) * (y - mean(Y)) for x, y in zip(X, Y)) / sum((x - mean(X)) ** 2 for x in X)
R = json.load(open("docs/research/nov17/results.json"))
for n, v, k in (("drop W", dW, "drop W"), ("drop B", dB, "drop B"), ("D", dW - dB, "PRIMARY D (W-B)"), ("trend", tr, "trend per 30 days B")):
    print(n, round(v, 5), "R:", R[k]["est"], "OK" if abs(v - R[k]["est"]) < 2e-5 else "MISMATCH")
print("completed games used for season margins:", R["n_results"])
