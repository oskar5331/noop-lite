# Install the CI build on an iPhone (no Mac needed)

CI builds an **unsigned** `.ipa` on every merge to `main`, or when someone starts it by hand. SideStore (or AltStore) signs
it with your own Apple ID on the phone. A free Apple ID works; the app then needs a refresh every 7 days
(SideStore does that in the background, your data stays).

## 1. Download the build
For a test build of another branch (e.g. `app-layer`): open
https://github.com/oskar5331/noop-lite/actions/workflows/ci.yml, press **Run workflow**, pick the
branch, and wait for the run (tests first, then the build). Agents can start it the same way through
the API (`POST .../actions/workflows/ci.yml/dispatches` with `ref`).

1. Open https://github.com/oskar5331/noop-lite/actions and pick the latest green run that has the
   **iOS unsigned .ipa** job (a `main` push or a manual run).
2. At the bottom, under **Artifacts**, download `NoopLite-unsigned-ipa`. GitHub hands you a `.zip`;
   it contains `NoopLite-unsigned.ipa`. Artifacts are kept 14 days.
3. Get the `.ipa` onto the iPhone: unzip it (Files app can, or unzip on a computer and AirDrop it).

## 2. Install with SideStore (or AltStore)
1. Install SideStore once by following https://sidestore.io (needs a computer for the first setup
   only). AltStore works the same way with AltServer on a computer.
2. In SideStore: **My Apps → +**, choose `NoopLite-unsigned.ipa`, sign in with your Apple ID if asked.
   The app includes a Live Activity extension; a free-account SideStore/AltStore install registers it as one more App ID.
3. If iOS says the developer is untrusted: Settings → General → VPN & Device Management → your Apple
   ID → *Trust*. iOS 16+ also needs Settings → Privacy & Security → **Developer Mode** on.

## 3. First launch and pairing
1. Open noop-lite. Nothing is uploaded anywhere; there is no account.
2. Free the strap from the official app: close the WHOOP app (or turn its Bluetooth access off in
   iOS Settings). Two apps cannot hold the strap at once.
3. **Settings tab** → Strap: *WHOOP 5.0 / MG* (default) → put the strap in pairing mode → **Scan and
   pair**. Allow Bluetooth, then accept the iOS **pairing request**.
4. The status line should go *Connected* → *Bonded · streaming*. The first history sync starts on its
   own; the Now tab shows a spinner while it runs.

## 4. What to test
- **Now tab:** status, live heart rate (keep the tab open), battery %, on/off wrist, last sync.
  *Sync now* starts an offload by hand.
- **Reconnect:** walk out of range and back, toggle Bluetooth, restart the phone. The strap should
  come back on its own (iOS may take a minute in the background).
- **Overnight:** wear it to bed with the phone nearby, open the app in the morning, let it sync.
  **History tab:** last night's sleep duration, resting HR and HRV (RMSSD). WHOOP 4.0 straps do not
  report sleep state, so sleep shows `--` there.
- **Silent alarm:** Settings → Haptic alarm on, wake time a few minutes ahead, stay connected. The
  strap should vibrate at that time. On WHOOP 5.0 this is experimental; the strap log shows what the
  strap reports back (`Alarm:` lines).
- **Export:** Settings → *Prepare CSV* or *Prepare JSON*, then *Share*. CSV gives nights, heart rate,
  R-R intervals and battery for the last 30 days.

## 5. Send a log when something is off
Settings → Diagnostics → **Prepare strap log** → **Share strap log** (Mail, Files, AirDrop…). Serials and
Bluetooth addresses are masked. The log covers this app run, so share it before force-quitting.

## Strap test (optional experiments)
Settings → turn on **Experiments** → **Strap test**. With the strap connected:
1. Tap the buzz buttons (×1, ×2, ×3, ×5) and note whether the pulse count you feel matches.
2. Double-tap the strap a few times and watch the "Double-taps this run" counter.
3. Tap **Alarm in 2 minutes**, lock the phone, wait. Note whether the strap buzzes on its own.
   Then tap **Restore my daily alarm**.
4. Tap **Prepare strap log** → **Share strap log** and send the log, with what you felt.

## Background sync test
iOS lets the app sync history in the background: a background refresh asked for every 15 minutes (iOS
decides when it really runs; none while Background App Refresh or Low Power Mode is off), and extra
time around every sync that starts while the phone is locked. To see what that buys, and what live heart
rate in the background costs:
1. Day A: Settings → Sync → **Live heart rate: Auto** (the default). Charge both to 100%, then Strap test
   → Debug log → **Battery test → Start**. Use the phone normally; after 24 h tap **End**: the result line
   (hours, strap and phone drop per hour, live HR hours) appears under **Last result** with Copy.
2. Day B: the same with **Live heart rate: Always**.
3. Each evening, Settings → **Share strap log** and look for these lines:
   - `Wake: source=bgRefresh|strapEvent|connect|hrPacket|foreground bg=yes sinceSync=903s` — what woke
     the app and how long since the last completed sync. With live HR off, `strapEvent` lines also show
     `eventGap=` (the time since the previous strap event).
   - `Sync: offload started … battery=78%` and `Sync: offload ended after 42s rows=1234 battery=78%`,
     followed by `Battery: phone=83% strap=78% 3912mV liveHR=off mode=auto`.
   - `BGRefresh: granted, plan=…` / `BGRefresh: done after …`, and `BGTask: granted, remaining 29s` /
     `BGTask: ended|expired after …`. An `expired` line means iOS cut a sync short.
4. Compare the two days: the gaps in `sinceSync`, how many `bgRefresh` wakes iOS granted, and the
   battery drop on strap and phone.

## Shortcuts card test
Checks whether a Shortcuts automation can put a Live Activity on the Lock Screen while noop-lite is not
on screen. The card shows "Test card", your next alarm (or "No alarm") and a 10-minute countdown; it greys
out after 15 minutes and is removed the next time you open the app (or with Strap test → **End test cards**).
1. Optional first check: Settings → Experiments → **Strap test** → **Show test card now**. A card should
   appear on the Lock Screen. If not, check iOS Settings → noop-lite → Live Activities is on.
2. Shortcuts app → **Automation** → **+** → **Time of Day**, a time 2-3 minutes ahead, **Daily**,
   **Run Immediately** → action **Show test card** (search "noop-lite").
3. Test A, app suspended: open noop-lite, then go to the Home Screen (don't swipe it away) and lock the
   phone. Wait for the automation time; note whether the card appears.
4. Test B, app not running: swipe noop-lite away in the app switcher, move the automation time ahead
   again, lock the phone and wait.
5. Open noop-lite, Settings → **Share strap log**, and send it with what you saw. The `Probe: test card`
   lines say how the app was started (`launch=`, `appState=`), whether Live Activities were allowed
   (`activitiesEnabled=`), the card id or the error iOS gave, and whether the strap was connected.

