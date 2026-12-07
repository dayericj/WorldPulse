#!/usr/bin/env python3
"""
Reference implementation of WorldPulse's on-device pressure-tendency
algorithm. The Swift version (Sources/PressureTendency.swift) must produce the
same results; keep the two in sync.

Algorithm (per device, run hourly on the last 3 h of pressure samples)
---------------------------------------------------------------------
1. Samples: (time, station pressure hPa, motion state) at ~1/min.
2. Stationary epochs: maximal runs of samples whose motion state starts with
   "stationary", with no gap longer than MAX_GAP_MIN between samples.
   A phone that moved (stairs, elevator, car) may have a new altitude/indoor
   offset, so a tendency window must lie inside ONE epoch.
3. For each window length W in (1 h, 3 h) ending at the evaluation time:
   take the epoch's samples inside the window. Valid only if they cover at
   least MIN_COVERAGE of the window's minutes.
4. Tendency = Theil-Sen slope (median of pairwise slopes; robust to an
   occasional step from HVAC/doors) x W. Uncertainty = standard error of the
   slope from residuals about the Theil-Sen line, x W.
5. Quality: number of sample-to-sample steps larger than STEP_FLAG_HPA.
   Flagged, not removed: real pressure jumps are the signal of interest.

Usage: python3 tools/tendency_reference.py export.csv [reference.csv]
"""
import math
import sys
from datetime import timedelta

MAX_GAP_MIN = 3.0
MIN_COVERAGE = 0.8
MAX_START_LAG_MIN = 15.0   # epoch must start within 15 min of the window start (binds for 3 h)
STEP_FLAG_HPA = 0.25
WINDOWS_H = (1, 3)


def stationary_epochs(samples):
    """samples: list of (datetime, p_hpa, motion) sorted by time."""
    epochs, cur = [], []
    for s in samples:
        still = s[2].startswith("stationary")
        if cur and (not still or (s[0] - cur[-1][0]).total_seconds() / 60 > MAX_GAP_MIN):
            epochs.append(cur)
            cur = []
        if still:
            cur.append(s)
    if cur:
        epochs.append(cur)
    return epochs


def theil_sen(ts, ps):
    slopes = []
    n = len(ts)
    for i in range(n):
        for j in range(i + 1, n):
            dt = ts[j] - ts[i]
            if dt > 0:
                slopes.append((ps[j] - ps[i]) / dt)
    slopes.sort()
    m = len(slopes)
    slope = slopes[m // 2] if m % 2 else 0.5 * (slopes[m // 2 - 1] + slopes[m // 2])
    resid0 = sorted(p - slope * t for t, p in zip(ts, ps))
    k = len(resid0)
    intercept = resid0[k // 2] if k % 2 else 0.5 * (resid0[k // 2 - 1] + resid0[k // 2])
    return slope, intercept


def tendency(window_samples, window_h):
    t0 = window_samples[0][0]
    ts = [(s[0] - t0).total_seconds() / 3600 for s in window_samples]   # hours
    ps = [s[1] for s in window_samples]
    slope, intercept = theil_sen(ts, ps)
    resid = [p - (slope * t + intercept) for t, p in zip(ts, ps)]
    n = len(ts)
    tm = sum(ts) / n
    sxx = sum((t - tm) ** 2 for t in ts)
    s = math.sqrt(sum(r * r for r in resid) / max(n - 2, 1))
    se_slope = s / math.sqrt(sxx) if sxx > 0 else float("inf")
    steps = sum(1 for a, b in zip(ps, ps[1:]) if abs(b - a) > STEP_FLAG_HPA)
    return dict(delta=slope * window_h, uncertainty=se_slope * window_h, n=n, steps=steps)


def evaluate(samples, at):
    """Tendency observations ending at time `at` (datetime)."""
    out = []
    for ep in stationary_epochs([s for s in samples if s[0] <= at]):
        if ep[-1][0] < at - timedelta(minutes=MAX_GAP_MIN):
            continue                                   # epoch not current
        for w in WINDOWS_H:
            start = at - timedelta(hours=w)
            win = [s for s in ep if s[0] >= start]
            if len(win) >= 3 and len(win) >= MIN_COVERAGE * w * 60 * 0.95 \
                    and (win[0][0] - start).total_seconds() / 60 <= min(w * 60 * (1 - MIN_COVERAGE), MAX_START_LAG_MIN):
                r = tendency(win, w)
                r.update(window_h=w, end=at)
                out.append(r)
    return out


if __name__ == "__main__":
    import pandas as pd
    sys.path.insert(0, __file__.rsplit("/", 1)[0])
    from compare_asos import load_export, load_reference

    d = load_export(sys.argv[1])
    b = d[d.sensor_type == "barometric"]
    samples = [(t.to_pydatetime(), p, m) for t, p, m in
               zip(b.tu, b.station_pressure_hpa, b.motion_state) if p and p > 0]
    first, last = samples[0][0], samples[-1][0]
    hours = pd.date_range(pd.Timestamp(first).ceil("h"), last, freq="h")
    obs = []
    for h in hours:
        obs += evaluate(samples, h.to_pydatetime())
    possible = len(hours) * len(WINDOWS_H)
    print(f"{len(obs)} tendency observations from {len(hours)} hourly evaluations "
          f"(valid-observation rate {len(obs) / possible:.0%})")
    df = pd.DataFrame(obs)
    if df.empty:
        sys.exit()
    print(df.groupby("window_h")[["delta", "uncertainty", "n", "steps"]].describe().round(3).T.to_string())

    # Parity check: recompute what the phone emitted (build 7+).
    dev = d[d.sensor_type == "pressure_tendency"].copy()
    if not dev.empty:
        for c in ["tendency_window_h", "tendency_uncertainty_hpa"]:
            dev[c] = pd.to_numeric(dev[c], errors="coerce")
        diffs = []
        for r in dev.itertuples():
            end = r.tu.to_pydatetime()
            mine = [o for o in evaluate(samples, end) if o["window_h"] == int(r.tendency_window_h)]
            diffs.append(abs(mine[0]["delta"] - r.value) if mine else float("nan"))
        dev["parity_diff"] = diffs
        missing = dev.parity_diff.isna().sum()
        print(f"\nParity vs on-device observations: {len(dev)} rows; "
              f"max |difference| {dev.parity_diff.max():.4f} hPa; "
              f"{missing} not reproducible (possible after an app relaunch before build 10, which reset the 3 h buffer)")
        bad = dev[dev.parity_diff > 0.01]
        if len(bad):
            print("MISMATCHES > 0.01 hPa:")
            print(bad[["tu", "tendency_window_h", "value", "parity_diff"]].to_string())

    if len(sys.argv) > 2:
        ref = load_reference(sys.argv[2])

        def ref_at(t):
            near = ref[(ref.index >= t - pd.Timedelta("12min")) & (ref.index <= t + pd.Timedelta("12min"))]
            if near.empty:
                return float("nan")
            i = abs(near.index - t).argmin()
            return near.ref.iloc[i]

        df["ref_delta"] = [ref_at(pd.Timestamp(r.end)) - ref_at(pd.Timestamp(r.end) - pd.Timedelta(hours=r.window_h))
                           for r in df.itertuples()]
        df["err"] = df.delta - df.ref_delta
        ok = df.dropna(subset=["err"])
        for w, g in ok.groupby("window_h"):
            inside = (g.err.abs() <= 2 * g.uncertainty + 0.34).mean()
            print(f"{w} h vs reference: n={len(g)} RMSE {math.sqrt((g.err ** 2).mean()):.2f} hPa, "
                  f"bias {g.err.mean():+.2f}; median stated uncertainty {g.uncertainty.median():.3f} hPa; "
                  f"{inside:.0%} within 2x uncertainty + reference rounding")
