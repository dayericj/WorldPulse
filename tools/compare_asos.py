#!/usr/bin/env python3
"""
WorldPulse pilot analysis: compare a phone export against a reference station.

Usage
-----
    pip3 install pandas
    python3 tools/compare_asos.py worldpulse_export.csv ksql.csv

Reference data (Iowa Environmental Mesonet, free). Download in a browser:
    https://mesonet.agron.iastate.edu/cgi-bin/request/asos.py?station=SQL&data=alti&year1=2026&month1=12&day1=1&year2=2026&month2=12&day2=2&tz=Etc/UTC&format=onlycomma
Change station (SQL = San Carlos, PAO = Palo Alto, SFO, SJC ...) and dates.
The file must have columns: station,valid,alti  (alti = altimeter setting, inHg, UTC times).

What it reports
---------------
1. Collection: readings per hour by sensor type, gaps in the pressure series.
2. Absolute agreement: phone sea-level pressure minus reference (offset mean/sd).
3. Pressure-change error over 1 h and 3 h: RMSE and bias vs. the reference,
   for ALL readings (ungated) and STATIONARY-only readings (motion-gated).
4. Short-term noise by motion state: scatter around a 15-minute rolling median.

Caveats printed with the results:
- Altimeter setting is not identical to sea-level pressure; use changes, not
  absolute values, as the primary comparison.
- Routine METAR altimeter is rounded to 0.01 inHg (0.34 hPa). That rounding
  alone puts a floor of roughly 0.14 hPa on change RMSE. ASOS 1-minute data
  gives a finer reference.
- The reference station is not co-located with the phone.
"""
import csv
import sys

import numpy as np
import pandas as pd

INHG_TO_HPA = 33.8639
NUMERIC = ["value", "confidence", "battery_level", "location_accuracy_m",
           "station_pressure_hpa", "sea_level_pressure_hpa", "altitude_m"]


def load_export(path):
    """Load a WorldPulse CSV. Repairs exports from build 5, where the device
    model (e.g. iPhone16,2) was written without quotes and split into two
    columns."""
    with open(path, newline="") as f:
        reader = csv.reader(f)
        hdr = next(reader)
        mi = hdr.index("device_model") if "device_model" in hdr else None
        rows = []
        for row in reader:
            if mi is not None and len(row) == len(hdr) + 1:
                row = row[:mi] + [row[mi] + "," + row[mi + 1]] + row[mi + 2:]
            if len(row) == len(hdr):
                rows.append(row)
    d = pd.DataFrame(rows, columns=hdr)
    for c in NUMERIC:
        if c in d:
            d[c] = pd.to_numeric(d[c], errors="coerce")
    d["tu"] = pd.to_datetime(d["timestamp_utc"], utc=True)
    if "motion_state" not in d:
        d["motion_state"] = "unknown"
    return d.sort_values("tu")


def load_reference(path):
    r = pd.read_csv(path)
    r = r[pd.to_numeric(r["alti"], errors="coerce").notna()].copy()
    r["tu"] = pd.to_datetime(r["valid"]).dt.tz_localize("UTC")
    r["ref"] = r["alti"].astype(float) * INHG_TO_HPA
    return r.set_index("tu").sort_index()


def phone_at(t, df, window="5min"):
    w = df[(df.index >= t - pd.Timedelta(window)) & (df.index <= t + pd.Timedelta(window))]
    return w["slp"].median() if len(w) else np.nan


def change_errors(ref, col, hours, tol="6min"):
    pairs = []
    for t in ref.index:
        t2 = t + pd.Timedelta(hours=hours)
        cand = ref.index[(ref.index >= t2 - pd.Timedelta(tol)) & (ref.index <= t2 + pd.Timedelta(tol))]
        if len(cand):
            pairs.append((ref.at[cand[0], col] - ref.at[t, col],
                          ref.at[cand[0], "ref"] - ref.at[t, "ref"]))
    a = np.array([p for p in pairs if not np.isnan(p[0])])
    if len(a) == 0:
        return None
    err = a[:, 0] - a[:, 1]
    return dict(n=len(a), rmse=float(np.sqrt(np.mean(err ** 2))),
                bias=float(err.mean()), mean_abs_ref=float(np.abs(a[:, 1]).mean()))


def main(export_path, ref_path):
    d = load_export(export_path)
    print(f"Export: {len(d)} readings, {d.tu.min()} to {d.tu.max()} (UTC)")
    for c in ["app_version", "device_model"]:
        if c in d:
            print(f"  {c}: {dict(d[c].value_counts())}")

    hours = (d.tu.max() - d.tu.min()).total_seconds() / 3600
    print("\n1. Readings per hour by type")
    print((d.sensor_type.value_counts() / max(hours, 1e-9)).round(1).to_string())

    b = d[d.sensor_type == "barometric"].copy()
    b["slp"] = b["sea_level_pressure_hpa"]
    if b["slp"].isna().all() or (b["slp"] == 0).all():
        print("\n  No sea_level_pressure_hpa values (builds before 5) - using value*1100.")
        b["slp"] = b["value"] * 1100
    b = b.set_index("tu")
    gaps = b.index.to_series().diff().dt.total_seconds() / 60
    big = gaps[gaps > 3]
    print(f"\n  Pressure readings: {len(b)}; gaps > 3 min: {len(big)}"
          + (f" (largest {big.max():.1f} min)" if len(big) else ""))

    ref = load_reference(ref_path)
    ref = ref[(ref.index >= b.index.min()) & (ref.index <= b.index.max())]
    if ref.empty:
        sys.exit("Reference data does not overlap the export time range.")
    still = b[b.motion_state.str.startswith("stationary")]
    ref["phone_all"] = [phone_at(t, b) for t in ref.index]
    ref["phone_still"] = [phone_at(t, still) for t in ref.index]
    off = ref["phone_all"] - ref["ref"]
    print(f"\n2. Absolute: phone minus reference = {off.mean():+.2f} hPa "
          f"(sd {off.std():.2f}, n={off.notna().sum()})")

    print("\n3. Pressure-change error vs reference")
    for label, col in [("ungated (all)", "phone_all"), ("gated (stationary)", "phone_still")]:
        for h in (1, 3):
            r = change_errors(ref, col, h)
            if r:
                print(f"  {label:20s} {h} h: RMSE {r['rmse']:.2f} hPa, bias {r['bias']:+.2f}, "
                      f"n={r['n']}  (mean |reference change| {r['mean_abs_ref']:.2f})")

    print("\n4. Short-term noise by motion state (sd around 15-min rolling median, hPa)")
    b["res"] = b["slp"] - b["slp"].rolling("15min", center=True).median()
    print(b.groupby("motion_state")["res"].agg(["count", "std"]).round(3).to_string())

    print("\nCaveats: altimeter setting is not sea-level pressure (compare changes, not "
          "absolutes); METAR altimeter is rounded to 0.34 hPa; reference is not co-located.")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
