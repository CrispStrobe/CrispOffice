"""Summarise build/typing_profile.json from the typing profile integration test.

Prints the slowest keystrokes (handler time, phases, GC overlapping the
handler span) and GC/frame totals.  Usage: keystroke_trace_report.py FILE
"""
import json
import sys


def percentile(sorted_values, fraction):
    if not sorted_values:
        return 0
    return sorted_values[round((len(sorted_values) - 1) * fraction)]


def covered_ms(intervals):
    """Elapsed time covered by at least one interval, in milliseconds."""
    end = float('-inf')
    total = 0
    for start, stop in sorted(intervals):
        total += max(0, stop - max(start, end))
        end = max(end, stop)
    return total / 1000


def report_layout_work(keys):
    # The fixture's burst has 25–35 ms scripted gaps. Classify by the script
    # so the same keystrokes remain grouped when the runner stretches them.
    if not keys or "scriptGapMs" not in keys[0]:
        return
    groups = {"ordinary cadence": [], "scripted burst": []}
    for key in keys:
        group = "scripted burst" if key["scriptGapMs"] < 40 else "ordinary cadence"
        groups[group].append(key)
    for name, group in groups.items():
        if not group:
            continue
        layout = sorted(key["phases"].get("layout", 0) for key in group)
        counts = [key["layoutStats"] for key in group]
        converged = sum(count["converged"] for count in counts)
        blocks = sum(count["blocksLaidOut"] for count in counts)
        translated = sum(count["blocksTranslated"] for count in counts)
        print(f"{name}: {len(group)} keys, layout p50 {percentile(layout, .5):.2f} "
              f"p95 {percentile(layout, .95):.2f} ms, "
              f"{converged} converged layouts, {blocks} blocks laid out, "
              f"{translated} blocks translated")


def main(path):
    data = json.load(open(path))
    keys = data.get("keys", [])
    timeline = data.get("timeline") or {}
    events = timeline.get("traceEvents", [])
    spans = {}
    for e in events:
        if e.get("name") != "KEY_HANDLER":
            continue
        k = (e.get("args") or {}).get("key")
        ident = e.get("id")
        ph = e.get("ph")
        if ph == "b":
            spans.setdefault(ident, {})["start"] = e["ts"]
            spans[ident]["key"] = k
        elif ph == "e":
            spans.setdefault(ident, {})["end"] = e["ts"]
    windows = {}
    for s in spans.values():
        if "start" in s and "end" in s and s.get("key") is not None:
            windows[int(s["key"])] = (s["start"], s["end"])
    # GC slices: complete events or begin/end pairs per thread and name.
    gc = []
    idle = 0.0
    open_ = {}
    for e in events:
        if e.get("cat") != "GC":
            continue
        ph = e.get("ph")
        name = e.get("name", "")
        key = (e.get("tid"), name)
        if ph == "X" and "dur" in e:
            span = (e["ts"], e["ts"] + e["dur"], name)
        elif ph == "B":
            open_.setdefault(key, []).append(e["ts"])
            continue
        elif ph == "E" and open_.get(key):
            span = (open_[key].pop(), e["ts"], name)
        else:
            continue
        if name == "NotifyIdle":
            idle += (span[1] - span[0]) / 1000
            continue
        if name in ("Scavenge", "MarkSweep", "MarkCompact",
                    "StartConcurrentMark", "EvacuateNewGeneration"):
            gc.append(span)
    gc_in = {}
    for k, (a, b) in windows.items():
        overlaps = []
        names = {}
        for s, t, n in gc:
            start, end = max(a, s), min(b, t)
            if end > start:
                interval = (start, end)
                overlaps.append(interval)
                names.setdefault(n, []).append(interval)
        # Concurrent or nested events can cover the same wall time.
        gc_in[k] = (covered_ms(overlaps), {
            name: covered_ms(intervals) for name, intervals in names.items()
        })
    handler = [k["handlerMs"] for k in keys]
    order = sorted(range(len(handler)), key=lambda i: -handler[i])
    srt = sorted(handler)
    if "writingPane" in data:
        print(f"Writing pane open: {data['writingPane']}")
        print(f"Proofing passes: {data['proofingPasses']}")
    if "minGapMs" in data:
        print(f"Minimum typing gap: {data['minGapMs']} ms")
    print(f"keystrokes {len(handler)} handler p50 {percentile(srt, .5):.2f} "
          f"p95 {percentile(srt, .95):.2f} "
          f"max {max(handler) if handler else 0:.2f} ms")
    if handler:
        print(f"first handler {handler[0]:.2f} ms")
    print(f"idle-time GC (NotifyIdle, between frames) {idle:.1f} ms")
    print(f"GC events {len(gc)}, summed event time {sum(t - s for s, t, _ in gc) / 1000:.1f} ms; "
          f"handler time overlapping GC {sum(v[0] for v in gc_in.values()):.1f} ms")
    print(f"GC overlap coverage: {len(windows)}/{len(keys)} keystrokes")
    frames = data.get("frames", [])
    if frames:
        b = sorted(f["buildMs"] for f in frames)
        r = sorted(f["rasterMs"] for f in frames)
        print(f"frames {len(frames)} build p50 {percentile(b, .5):.2f} "
              f"p95 {percentile(b, .95):.2f} max {b[-1]:.2f}; "
              f"raster p50 {percentile(r, .5):.2f} "
              f"p95 {percentile(r, .95):.2f} max {r[-1]:.2f} ms")
    report_layout_work(keys)
    print("slowest keystrokes:")
    for i in order[:10]:
        ph = keys[i].get("phases", {})
        top = sorted(ph.items(), key=lambda kv: -kv[1])[:6]
        g = gc_in.get(i)
        gc_label = "GC unavailable" if g is None else (
            f"GC {g[0]:.2f} {dict((n, round(v, 2)) for n, v in g[1].items())}"
        )
        print(f"  key {i}: {handler[i]:.2f} ms; {gc_label}; "
              + ", ".join(f"{n}={v}" for n, v in top))
    totals = {}
    for k in keys:
        for n, v in k.get("phases", {}).items():
            totals[n] = totals.get(n, 0) + v
    print("phase totals (ms over all keystrokes):")
    for n, v in sorted(totals.items(), key=lambda kv: -kv[1])[:15]:
        print(f"  {v:9.1f}  {n}")


if __name__ == "__main__":
    main(sys.argv[1])
