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
