"""Issue 676: side figures for the write-up, after the independent review. Decides nothing.
Large neutral games, what one game does to one listing, and a summary of the pregame margin checks of 2026-12-30.
Usage: python tools/wpa_change_board_extra.py <scratch folder>"""
import csv, glob, json, sys
from collections import Counter
import numpy as np
S = sys.argv[1]; RULES = json.load(open("docs/research/wpa_change_board_rules.json", encoding="utf-8"))
SKIP = {g["game_id"] for g in RULES["margins"]["excluded_games"]}  # the Cup final
N5 = [r for r in csv.DictReader(open("docs/research/wpa_change_board_listed.csv", encoding="utf-8")) if r["season"] == "2025-26" and r["run"] == "real" and r["stat"] == "wpa_neutral" and r["n"] == "5"]
# The one-player example: who is listed most often in neutral last 5, on the first night listed. GAME, set below, is the
# largest neutral game among the 5 recent ones of that night.
PLAYER = Counter(r["id"] for r in N5).most_common(1)[0][0]; NIGHT = min(r["night"] for r in N5 if r["id"] == PLAYER)
pg = []; peak = {}
for f in glob.glob(S + "/backfill/season/wpa_games/*.json"):
    g = json.load(open(f, encoding="utf-8"))
    if g["game_id"] in SKIP: continue
    peak[g["game_id"]] = g["biggest_swing"]
    pg += [(g["game_id"], p["player_id"], p["wpa_total"], p["wpa_neutral_total"]) for p in g["players"]]
top = max(pg, key=lambda r: abs(r[3]))
date = {(r["game_id"], r["id"]): (r["date"], float(r["min"])) for r in csv.DictReader(open(S + "/box_clean_2026.csv"))}
rows = sorted((*date[(g, i)], g, n) for g, i, _, n in pg if i == PLAYER and (g, i) in date and date[(g, i)][0] <= NIGHT)
rng = np.random.default_rng(676)
def p(z, n=5, B=200000):
    m = np.array([r[1] for r in z]); x = np.array([r[3] for r in z])
    gap = lambda s, t: np.abs(s / t - (x.sum() - s) / (m.sum() - t))
    k = np.argsort(rng.random((B, len(z))), axis=1)[:, :n]
    return float(((gap(x[k].sum(1), m[k].sum(1)) >= gap(x[-n:].sum(), m[-n:].sum()) * (1 - 1e-9)).sum() + 1) / (B + 1))
listed = [r for r in N5 if r["id"] == PLAYER]
GAME = max(rows[-5:], key=lambda r: abs(r[3]))[2]
one = next(r for r in pg if r[0] == GAME and r[1] == PLAYER)
M = json.load(open(S + "/margins/margins_results.json", encoding="utf-8")); c = M["calibration"]; c["rows"] = [r for r in c["rows"] if str(r["group"]) in "12345"]; K = M["compare_hindsight"]; G = sum(k["games"] for k in K)
flag = [r["group"] for r in c["rows"] if r["team_low"] * r["team_high"] > 0 and r["week_low"] * r["week_high"] > 0]
out = {"neutral_games": {"player_games": len(pg), "beyond_one": sum(abs(r[3]) > 1 for r in pg), "beyond_one_plain": sum(abs(r[2]) > 1 for r in pg),
         "largest": {"game_id": top[0], "plain": top[2], "neutral": top[3], "biggest_swing_period": peak[top[0]]["period"], "biggest_swing_clock_sec": peak[top[0]]["clock_sec"]}},
       "one_player": {"name": listed[0]["name"], "listings": len(listed), "game_id": GAME, "plain": one[2], "neutral": one[3], "night": NIGHT, "p_with": p(rows), "p_without": p([r for r in rows if r[2] != GAME])},
       "margins": {"source_commit": M["source_commit"], "moved_by_later_results": M["lookahead"]["moved_to_cut"], "dates": M["lookahead"]["dates"], "planted_leak_dates_caught": M["lookahead"]["planted_leak"]["dates_caught"],
         "file_cut_moved": M["lookahead"]["file_cut"]["moved"], "file_cut_games": M["lookahead"]["file_cut"]["games_to_date"], "games": sum(r["games"] for r in c["rows"]), "slope": c["slope"], "slope_team": c["slope_team"], "slope_week": c["slope_week"],
         "fifths": c["rows"], "fifths_flagged": flag, "flagged_rows": [r for r in c["rows"] if r["group"] in flag], "mean_result_minus_margin": sum(r["games"] * r["difference"] for r in c["rows"]) / sum(r["games"] for r in c["rows"]),
         "miss": {k: M["miss"][k]["mean_abs_miss"] for k in ("margin", "hindsight", "home_only")}, "hindsight_by_month": [{k: r[k] for k in ("month", "games", "mean_abs_difference")} for r in K],
         "hindsight_mean_abs_difference": sum(r["games"] * r["mean_abs_difference"] for r in K) / G}}
open("docs/research/wpa_change_board_extra.json", "w", encoding="utf-8", newline="\n").write(json.dumps(out, indent=1) + "\n"); print(json.dumps(out)[:2600])
