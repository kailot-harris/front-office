"""Second witness: first commit of matchups_slates.json that shows each logged forecast."""
import csv, json, subprocess, datetime as dt, collections
F = "web/public/data/matchups_slates.json"; G = "docs/research/nov17/games.csv"
rows = list(csv.DictReader(open(G)))
want = {r["espn_id"]: r for r in rows}
first, seen_basis = {}, collections.Counter()
log = subprocess.run(["git", "log", "--reverse", "--format=%H %ct", "--until=2026-12-24", "origin/main", "--", F], capture_output=True, text=True).stdout.split("\n")
for line in filter(None, log):
    sha, ct = line.split()
    r = subprocess.run(["git", "show", f"{sha}:{F}"], capture_output=True)
    try: d = json.loads(r.stdout)
    except Exception: continue
    for g in d.get("matchups", []):
        w = want.get(str(g.get("game_id"))); q = g.get("predicted_home_win_prob")
        if w and w["espn_id"] not in first and q is not None and "log" in str(g.get("projection_basis")) and abs(q - float(w["p"])) < 6e-4:
            first[w["espn_id"]] = int(ct); seen_basis[g["projection_basis"]] += 1
P = lambda s: dt.datetime.strptime(s, "%Y-%m-%d %H:%M:%S").replace(tzinfo=dt.timezone.utc).timestamp()
c = collections.Counter(); per = collections.defaultdict(collections.Counter)
for r in rows:
    t = first.get(r["espn_id"]); tip = P(r["tip"] if len(r["tip"]) > 10 else r["tip"] + " 00:00:00")
    r["published_first"] = dt.datetime.fromtimestamp(t, dt.timezone.utc).strftime("%Y-%m-%d %H:%M:%S") if t else ""
    pub = "never" if t is None else ("before" if t < tip else "after")
    b = r["backup_first"]; bk = "NA" if b in ("", "NA") else ("before" if P(b) < tip else "after")
    r["witness"] = "yes" if "before" in (pub, bk) else "no"
    c[(pub, bk)] += 1; per[(r["late"], r["batch"])][r["witness"]] += 1
print("commits", len(log) - 1, dict(seen_basis)); print("(published, backup):", dict(c))
for k in sorted(per): print(k, dict(per[k]))
w = csv.DictWriter(open(G, "w", newline=""), rows[0].keys()); w.writeheader(); w.writerows(rows)
