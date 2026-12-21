# noop-lite roadmap

What is planned beyond the MVP in [PLAN.md](PLAN.md), roughly in order. The owner decides the order and
approves each item before it is built; an item here is not approval to build it. Scope rules in
[AGENTS.md](../AGENTS.md) still apply: an item that needs a scope exception gets it there, with the
owner's OK, when it is approved.

Status words: **testing** (built, waiting for the owner's strap test), **in progress**, **waiting**
(waiting for the owner's choice or mockup approval), **idea** (not planned in detail yet).

## Near term

| Item | Status | Where |
|---|---|---|
| Fix short sleep logging (reconnect pause, sleep counting) | in progress | #31 |
| Battery test build (Battery log lines, Live heart rate Auto / Always) | testing | #29 |
| Strap alerts (off-wrist reminder, charging alerts, battery pack %) | waiting (mockups) | #22, #24 |
| Movement nudge (buzz after sitting still) | waiting (choices) | project report |
| Night / sleep page redesign | waiting (pick) | project mockups |

## Day timeline

A simple view of the day's events, grouped by day, newest day first. It shows what the app detects or
the owner adds: workouts, strap off and on, charging, sleep from the strap, alarms rung and stopped,
double-taps, sync gaps. It answers "what did I do yesterday?" and "when did these steps happen, and
when did they reach the phone?". It is a list of events, not a minute-by-minute report.

1. **v1, read-only list** (idea): built from data already stored (strap events, sleep flag, step
   counts, workout sessions); no new strap commands, no new tables. Tapping a workout opens its summary.
2. **Edit and add** (idea): fix an event's times, delete it, add a forgotten workout afterwards from
   the stored heart rate.
3. **Detected activity** (idea): a walk or run found in the step data shows as one event with its
   duration.

## Later

| Item | Status |
|---|---|
| Workout recording phase 2 (heavy motion data) and phase 3 (period review) | idea |
| Alarm clock later phases (timers, snooze) | idea |
