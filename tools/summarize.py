#!/usr/bin/env python3
"""Turn results/*.jsonl into results/summary.md and results/summary.json.

Refuses drill files that mix code stamps. Writes the summary, then exits 1 if
any run failed a check, restored a snapshot other than the expected one, was
not detected as expected, or if a scenario has fewer runs than the others.
"""
import json
import os
import statistics
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(ROOT, "results")


def jl(name):
    path = os.path.join(RES, name)
    if not os.path.exists(path):
        return []
    with open(path) as f:
        return [json.loads(line) for line in f if line.strip()]


def s(ms):
    return round(ms / 1000, 1)


def stats(values):
    v = sorted(values)
    return {"n": len(v), "median": s(statistics.median(v)), "min": s(v[0]), "max": s(v[-1])}


def fmt(st):
    return f'{st["median"]} ({st["min"]}-{st["max"]})'


PROBLEMS = []


def passed(ver, scenario):
    if ver.get("plakar_check") != "OK":
        return False
    if scenario in ("delete", "tamper", "rollback", "total-loss"):
        for st in ("network", "app"):
            if not (ver.get(f"{st}_raw_sha256_match") and ver.get(f"{st}_pull_sha256_match")
                    and ver.get(f"{st}_matches_apply_log") and ver.get(f"{st}_plan_exit") == 0):
                return False
    if scenario in ("wipe", "total-loss"):
        if not ver.get("ci_sha256_match"):
            return False
    return True


def main():
    out = {}
    lines = ["# Results", ""]
    with open(os.path.join(RES, "versions.txt")) as f:
        lines += ["```text", f.read().strip(), "```", ""]

    sched = jl("schedule.jsonl")
    if sched:
        out["schedule"] = {
            "cycles": len(sched),
            "apply_s": stats([r["apply_ms"] for r in sched]),
            "backup_s": stats([r["backup_ms"] for r in sched]),
            "set_bytes": sched[-1]["set_bytes"],
            "store_bytes_first": sched[0]["store_bytes"],
            "store_bytes_last": sched[-1]["store_bytes"],
        }
        sc = out["schedule"]
        lines += [
            "## Scheduled backups", "",
            f'{sc["cycles"]} cycles of "apply a small change to both stacks, then back up". '
            "Seconds, median (min-max).", "",
            "| Step | Seconds |", "|---|---|",
            f'| Apply both stacks | {fmt(sc["apply_s"])} |',
            f'| Backup (2 state pulls + CI export + one snapshot) | {fmt(sc["backup_s"])} |', "",
            f'Backed-up set: {sc["set_bytes"]:,} bytes. Store after cycle 1: {sc["store_bytes_first"]:,} bytes; '
            f'after cycle {sc["cycles"]}: {sc["store_bytes_last"]:,} bytes.', "",
        ]

    drills = jl("drills.jsonl")
    if not drills:
        PROBLEMS.append("no drill results")
    if drills:
        stamps = {d["stamp"] for d in drills}
        if len(stamps) != 1:
            sys.exit(f"refusing: drills.jsonl mixes code stamps {sorted(stamps)}")
        out["drill_stamp"] = stamps.pop()
        out["drills"] = {}
        lines += ["## Drills", "", f'Code stamp `{out["drill_stamp"]}`. Seconds, median (min-max).', "",
                  "| Scenario | Runs | All checks passed | Restored the expected snapshot | Detect | Restore | Verify |",
                  "|---|---|---|---|---|---|---|"]
        for sc in ("delete", "tamper", "rollback", "wipe"):
            rows = [d for d in drills if d["scenario"] == sc]
            ok = sum(passed(d["verify"], sc) and d.get("verify_exit") == 0 for d in rows)
            right = sum(d["restored_from"] == d["expected_good"] for d in rows)
            if ok != len(rows) or right != len(rows):
                PROBLEMS.append(f"{sc}: {ok}/{len(rows)} verified, {right}/{len(rows)} expected snapshot")
            if any(d.get("scheduled_exit") != 3 for d in rows):
                PROBLEMS.append(f"{sc}: the scheduled job did not alert (exit 3) in every run")
            det = stats([d["detect_ms"] for d in rows])
            rst = stats([d["restore_ms"] for d in rows])
            ver = stats([d["verify_ms"] for d in rows])
            out["drills"][sc] = {"runs": len(rows), "passed": ok, "expected_snapshot": right,
                                 "detect_s": det, "restore_s": rst, "verify_s": ver}
            lines.append(f"| {sc} | {len(rows)} | {ok} | {right} | {fmt(det)} | {fmt(rst)} | {fmt(ver)} |")
        tam = [d for d in drills if d["scenario"] == "tamper"]
        flagged = sum(sorted(d["detected"]) == ["app", "network"] for d in tam)
        out["drills"]["tamper"]["both_states_flagged"] = flagged
        rb = [d for d in drills if d["scenario"] == "rollback"]
        rb_flagged = sum(d["detected"] == ["app"] for d in rb)
        out["drills"]["rollback"]["app_flagged"] = rb_flagged
        refused = sum(d.get("bad_snapshot_restore_refused") is True for d in tam + rb)
        out["drills"]["bad_snapshot_restore_refused"] = refused
        counts = {sc: out["drills"][sc]["runs"] for sc in ("delete", "tamper", "rollback", "wipe")}
        if len(set(counts.values())) != 1:
            PROBLEMS.append(f"uneven run counts {counts}")
        if flagged != len(tam) or rb_flagged != len(rb) or refused != len(tam) + len(rb):
            PROBLEMS.append("a tamper or rollback run was not flagged as expected or its bad snapshot was not refused")
        for d in drills:
            if d["scenario"] in ("delete", "wipe") and d["detected"] != {"backup_refused": True}:
                PROBLEMS.append(f'{d["scenario"]} round {d["round"]}: backup was not refused')
        lines += ["", f"Tamper runs where the detector flagged both changed states: {flagged} of {len(tam)}.",
                  f"Tamper and rollback runs where restore.sh refused the snapshot holding the bad state: {refused} of {len(tam) + len(rb)}.",
                  f"Rollback runs where the detector flagged exactly the app state: {rb_flagged} of {len(rb)}.", ""]

    off = jl("offline.jsonl")
    if off:
        copies = [o for o in off if o["step"] == "copies"][0]
        out["copies"] = copies
        lines += ["## Offsite copy and ptar", "",
                  f'sync to the second store: {s(copies["sync_ms"])} s; ptar export: {s(copies["ptar_ms"])} s; '
                  f'{copies["snapshots"]} snapshots. Primary store {copies["primary_bytes"]:,} bytes, '
                  f'second store {copies["offsite_bytes"]:,} bytes, ptar {copies["ptar_bytes"]:,} bytes.', "",
                  "Live data and primary store lost (both states, the CI store, the primary Plakar store), restored from each copy:", "",
                  "| Copy | Runs | All checks passed | Restore | Verify |", "|---|---|---|---|---|"]
        out["total_loss"] = {}
        loss = [o for o in off if o["step"] == "total-loss"]
        if len({o["copy"] for o in loss}) != 2 or len({sum(o["copy"] == c for o in loss) for c in ("offsite", "ptar")}) != 1:
            PROBLEMS.append("offline runs are missing a copy or have uneven counts")
        if len({o["snapshot"] for o in loss}) != 1:
            PROBLEMS.append("offline runs restored different snapshots")
        for c in ("offsite", "ptar"):
            rows = [o for o in off if o.get("copy") == c]
            ok = sum(passed(o["verify"], "total-loss") and o.get("verify_exit") == 0 for o in rows)
            if ok != len(rows):
                PROBLEMS.append(f"total loss from {c}: {ok}/{len(rows)} verified")
            rst = stats([o["restore_ms"] for o in rows])
            ver = stats([o["verify_ms"] for o in rows])
            out["total_loss"][c] = {"runs": len(rows), "passed": ok, "restore_s": rst, "verify_s": ver}
            lines.append(f"| {c} | {len(rows)} | {ok} | {fmt(rst)} | {fmt(ver)} |")
        lines.append("")

    oc = jl("open-cost.jsonl")
    if oc:
        out["open_cost"] = {k: stats([o["ms"] for o in oc if o["store"] == k]) for k in ("encrypted", "plaintext")}
        lines += ["## Opening a store", "",
                  f'`plakar ls` on a one-snapshot store: encrypted {fmt(out["open_cost"]["encrypted"])} s, '
                  f'plaintext {fmt(out["open_cost"]["plaintext"])} s (5 runs each).', ""]

    for name, key in (("secrets-grep.json", "secrets_grep"), ("state-push-check.json", "state_push_check")):
        p = os.path.join(RES, name)
        if os.path.exists(p):
            with open(p) as f:
                out[key] = json.load(f)
            lines += [f"## {name}", "", "```json", json.dumps(out[key], indent=2), "```", ""]

    with open(os.path.join(RES, "summary.json"), "w") as f:
        json.dump(out, f, indent=2)
    with open(os.path.join(RES, "summary.md"), "w") as f:
        f.write("\n".join(lines))
    print("\n".join(lines))
    if PROBLEMS:
        sys.exit("summary written, but the experiment has problems:\n- " + "\n- ".join(PROBLEMS))


if __name__ == "__main__":
    main()
