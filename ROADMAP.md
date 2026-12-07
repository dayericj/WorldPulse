# WorldPulse Roadmap

Focus: NOAA SBIR Phase I (Topic 9.1, Extreme Events). Motion-gated, on-device
pressure-change observations from ordinary iPhones, validated against reference
stations, sent without persistent identifiers.

★ = do before submitting the Phase I proposal.
Check items off as they're done, with the build number or branch.

## Done

- [x] Git history; cleanup of `.bak` files, old source trees and stale `project.yml`; entitlements moved to `Sources/` (main)
- [x] Every reading saved to disk; upload queue removes readings only after server confirmation (build 4, `week1-data-integrity`)
- [x] Random/simulated values removed from release builds; no placeholder San Jose grid cell (build 4)
- [x] Collection continues while locked (`locked-phone-collection`)
- [x] Battery reductions: 14%/h → ~6%/h; readings ~435/h → ~65/h (`battery-budget`, `reading-rate`)
- [x] Opt-in consents; consent and onboarding text matches what the app does (`opt-in-consents`)
- [x] Pressure/altitude fields actually saved (CodingKeys bug); phone model + motion state on every reading; daily-rotating device ID (build 5, `experiment-data`)
- [x] CSV quoting fix; compute loop fix; `tools/compare_asos.py` (build 6, `analysis-tools`)
- [x] On-device pressure-change observations with uncertainty; `tools/tendency_reference.py` with parity check (build 7, `pressure-tendency`)
- [x] Pilot UI: 3 tabs (Now, Pressure, Privacy); sound, health, device-availability, seismic alerts and demo content switched off and hidden (build 8, `pilot-ui`)
- [x] Accurate permission prompts; pilot label without device count (build 9)
- [x] Per-reading quality: measured pressure noise (hPa) + confidence from noise, motion and jumps (replaces fixed 0.88); thermal state on every reading; 3 h tendency buffer restored from disk after relaunch (build 10, `data-quality`)
- [x] First result: 1 phone, 1 night vs. KSQL: 1 h change RMSE 0.24 hPa, 3 h 0.23 hPa, bias ≈ 0; stationary noise 0.027 hPa vs. ~0.18 moving
- [x] Second result (build 9, 2026-12-01/02): two co-located iPhone 12 Pro Max (iPhone13,4), 16–18 h each, no cellular service
  - Pressure every minute, no gaps; ~57 readings/h; 91–92% valid-observation rate (phones still all night)
  - Parity: 61/62 on-device tendency observations match the Python reference within 0.0002 hPa (1 at 0.012, window-edge timestamp rounding)
  - Phone-to-phone: 1 h changes agree to 0.008 hPa RMS, 3 h to 0.024; fixed offset 0.08 hPa, steady all night (sd 0.014)
  - vs KSQL: 1 h change RMSE 0.16–0.17 hPa, 3 h 0.13–0.14, bias ≈ 0 (KSQL rounding floor ≈ 0.14)
  - Battery: whole phone ~0.8–0.9%/h (95% → 80%); WorldPulse = 7% of battery use, 8.5 h background since midnight
- [x] Third result (build 10, 2026-12-02/03): 3 phones. A: iPhone 12 Pro Max still all day + night. B: iPhone 15 Pro Max (iPhone16,2) with cellular, carried. C: iPhone 12 Pro Max without service, carried. All three on one desk 9:22 PM–6:30 AM, unplugged
  - Overnight, all 3 phones (two models): 1 h changes agree to 0.005 hPa RMS (max 0.010); 3 h 0.007–0.025 RMS; offsets steady (sd 0.008–0.016 hPa; A–C offset −0.10 hPa ≈ height/sensor)
  - vs KSQL overnight: 1 h RMSE 0.16, 3 h 0.13 for every phone, bias ≈ 0 (at the KSQL rounding floor)
  - Daytime, carried phone vs still phone: gated 1 h observations 0.006 hPa RMS (4 of 10 hours available); ungated 1 h 0.12–0.14 RMS, max 0.35 (a ~3 m height change 12:15–1:45 shows on both carried phones). Gating works; the cost is availability
  - Daily phone: 0 gated daytime observations (still 48% of minutes, never an unbroken hour); 109-min gap 5:37–7:25 PM as battery fell to 10% (low-battery policy + Low Power Mode), then charged
  - Battery (5% steps): still A 0.9%/h day, 0.6%/h night; carried C 2.3%/h day, 1.7%/h night; daily phone 9%/h whole-phone with normal use (not attributable without Settings → Battery share)

- [x] Build 12 (`cleanup`): removed 18 old files (HealthKit, wellness, sound, seismic/accelerometer, alerts, Cities/score, Global Events, Dashboard, demo and simulator feeds); HealthKit entitlement and Health/microphone permission strings removed; no notification prompt; no more `compute`, `audio`, `motion`, `seismic` or spike/front event rows; 3 h observations need the still period to start within 15 min of the window start (Python reference updated to match)

## A. Before submitting (app and data)

- [ ] ★ App Attest (moved up from D): proof each reading comes from a genuine iPhone running WorldPulse, not a script. Needed before any data is sold; anonymous, works with the daily-rotating device ID
- [x] Permanently move HealthKit, wellness, seismic, Cities, Global Events, Dashboard and compute code out of the main build (now only hidden/disabled; keep on a branch); remove HealthKit entitlement and usage strings (build 12, `cleanup`)
- [ ] Wire SimulatedDataBanner/DemoBadge into any screen that shows demo content (demo builds only)
- [ ] ★ Audit old pilot CSVs for invented sample rows (grid cell 829,-2709); redo the r = 0.97 claim on clean data as error in hPa
- [ ] Privacy epsilon: apply noise at aggregation, or remove the field and the claim
- [ ] Clean up: unused `noise()` functions, debug `print` statements, visible DEMO labels on all demo content
- [x] Stop recording legacy `barometric_spike` rows (fired every ~10 s on the carried daily phone, values 0.3–0.5 hPa = height changes, not weather) (build 12, `cleanup`)
- [x] 3 h observation with partial coverage: slope × 3 h over a 2.4 h epoch missed by 0.12 hPa (phone C, 5 PM, accelerating rise). Require the epoch to start within ~15 min of the window start, or report the change over the covered span (build 12, `cleanup`)

## B. Battery

- [ ] ★ Battery on a daily phone WITH cellular service and normal use (spare phones without service measured ~0.8–0.9%/h whole-phone)
- [ ] If still > ~5%/h: location accuracy 1 km → 3 km, tested as the only change

## C. Phase I experiment

- [ ] ★ Finer reference: ASOS 1-minute data and/or a calibrated desk barometer next to 1–2 phones
- [ ] ★ Write the "pressure jump" event definition before collecting data (rise ≥ X hPa within Y min at the reference)
- [x] Carry one phone normally for a day while a second stays still: first real gated vs. ungated test (build 10, see Done)
- [x] 24 h charging test (build 11, 2026-12-03 9:37 PM → 12-05 11:34 AM, 38 h): A plugged in (stayed at 100%), C unplugged, same desk. Offset C−A −0.088 hPa, drift −0.004 hPa/day, daily wobble ~0.03 hPa (largest midday); 1 h changes agree 0.009 hPa RMS, 3 h 0.012; thermal state nominal throughout; no gaps > 1.1 min on either phone; 37 one-hour observations each (nearly every hour, day and night). C unplugged: 100% → 30% (~1.8%/h). Charging does not measurably affect readings → spare phones on chargers are valid stations
- [ ] ★ Spare-phone stations (idea from Acurast's old-phones-as-nodes and DreamLab's overnight-on-charger): old iPhones left plugged in on a shelf = still all day, known height, an observation every hour. Add a small fixed set alongside carried phones to the Phase I plan; fixes the daytime gap (daily phone gave 0 daytime observations). Charging test passed
- [ ] ★ Recruit 2–3 more phones carried normally for several days (TestFlight external beta)
- [ ] Phones of different models (so far iPhone13,4 and iPhone16,2; overnight 1 h agreement 0.005 hPa across both)
- [ ] 15-minute window, after the build 7 parity check passes and the finer reference is in place
- [ ] Report coverage by phone model and valid-observation rate per phone-hour
- [ ] Replace "1 hPa per 8 m" with the standard (hypsometric) reduction; recalibrate altitude when the phone moves (absolute pressure only)

## D. Backend and data delivery

- [ ] Backend: upload endpoint + storage; then set `UploadService.backendEnabled = true`
- [ ] Server-side deletion design compatible with daily IDs
- [ ] Aggregate by 5 km cell, with cross-checks between phones in the same cell
- [ ] Output format for buyers: GeoJSON and/or OGC SensorThings, with uncertainty and quality flags per observation

## E. Engineering quality

- [ ] Add an Xcode test target; unit tests for `PressureTendency` using fixtures generated by the Python reference
- [ ] Swift 6 strict concurrency; raise the minimum iOS version to 17 (currently 16)
- [ ] Merge the branch stack into `main` via pull requests; give the Claude GitHub app write access
- [ ] Stronger file protection / encryption at rest where background writing allows it

## F. App Store readiness

- [ ] Clear user-facing reason for background location (Apple reviews this closely)
- [ ] Privacy policy and App Store privacy labels matching what is actually collected
- [ ] Contributor value: local pressure-change alerts; later an optional Pro tier

## G. Proposal and business

- [ ] Contributor framing: "contributes while you sleep" (honest: overnight is when the data is best). Give contributors something back (Home A "last night" card). DreamLab closed when volunteers' sense of need faded: retention needs a visible return
- [ ] Not adopting: compute jobs on users' phones (App Store 2.4.2, battery, heat skews pressure), token/crypto rewards, two-sided marketplace
- [ ] ★ Phase I project narrative around the narrowed research question, with the overnight result as preliminary data
- [ ] ★ Letter of support from UW (Mass or McNicholas)
- [ ] ★ 2–3 conversations with potential data buyers (National Mesonet Program contact, a private weather company): format, update frequency, value
- [ ] Watch for the FY27 NOAA SBIR NOFO (opens Fall 2026); confirm the topic numbering
- [ ] Confirm SAM.gov registration for OTD Group LLC is active

## H. Phase II and later (parked)

- [ ] Correct for movement (stairs, elevators, GPS altitude) so moving phones contribute
- [ ] Fleet devices docked at depots: organization enrollment, device management (MDM), company dashboard, iPad testing
- [ ] Forecast-impact experiments with UW (assimilating phone data into weather models)
- [ ] Coastal flood verification, only after the pressure pilot, with real camera analysis and no simulated data
