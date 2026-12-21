# Set up and build noop-lite on a Mac

This guide gets you from nothing to the app running on your iPhone.

## 1. Install the tools

| Tool | Version | How |
|---|---|---|
| macOS | 14 or newer | |
| Xcode | 16 or newer (Swift 6 toolchain) | Mac App Store, then open it once to install components |
| Command line tools | matching Xcode | `xcode-select --install`, then `sudo xcode-select -s /Applications/Xcode.app` |
| XcodeGen | 2.40+ | `brew install xcodegen` (needs [Homebrew](https://brew.sh)) |

Check: `swift --version` and `xcodegen --version` both print a version.

## 2. Get the code

```sh
git clone https://github.com/oskar5331/noop-lite.git && cd noop-lite
```

## 3. Run the package tests

No Xcode project, iPhone or strap needed. The first run downloads GRDB through Swift Package Manager.
```sh
(cd Packages/WhoopProtocol && swift test)     # ~600 tests
(cd Packages/WhoopStore && swift test)        # ~460 tests
```
One test class or one test: `swift test --filter Whoop5RRTests` or
`swift test --filter Whoop5RRTests/<testName>`.

You can also open a package folder directly in Xcode (`xed Packages/WhoopStore`) and press ⌘U.

## 4. Decode strap frames from the command line (optional)
```sh
cd Packages/WhoopProtocol
swift run whoop-decode --family whoop5 --hex <frame-hex>
swift run whoop-decode --help
```

## 5. Run the app tests (Simulator)

No strap needed: `AppTests/` replays recorded strap frames through a fake transport.
```sh
xcodegen generate
xcodebuild -scheme NoopLite -destination 'platform=iOS Simulator,name=iPhone 16' test
```
(Use any simulator `xcrun simctl list devices available` shows; in Xcode, ⌘U.)

## 6. Build the iPhone app

No Mac at hand? CI builds an unsigned `.ipa` on every merge to `main` or a manual run; see [INSTALL_IPHONE.md](INSTALL_IPHONE.md).

The iOS Simulator has no Bluetooth, so the app must run on a real iPhone to talk to the strap.

1. **Local signing settings (once).** Create `Config/Local.xcconfig` (gitignored) with:
   ```
   BUNDLE_ID_PREFIX = com.yourname
   DEVELOPMENT_TEAM = ABCDE12345
   ```
   Your Team ID is in Xcode → Settings → Accounts → (your Apple ID) → team. A free Apple ID works.
   The bundle id prefix must be unique to you, or the install collides with any other noop build.
2. **Generate the Xcode project:** `xcodegen generate`, then `open NoopLite.xcodeproj`.
   Re-run `xcodegen generate` whenever files are added or removed or `project.yml` changes.
   Never commit the `.xcodeproj`; `project.yml` is the source of truth.
3. **Prepare the iPhone (once):** connect it by cable and tap *Trust*. Turn on
   Settings → Privacy & Security → **Developer Mode** and restart when asked.
4. **Run:** in Xcode pick the `NoopLite` scheme and your iPhone as the destination, then press ⌘R.
   The first time, iOS blocks the app until you allow it: Settings → General →
   **VPN & Device Management** → your Apple ID → *Trust*.
5. **Pair the strap:** take the strap out of the official WHOOP app's control first (close that app,
   or forget the strap there), then in noop-lite open Settings, pick *WHOOP 5.0 / MG*, put the strap in pairing mode and tap
   *Scan and pair*. Allow Bluetooth and accept the iOS pairing prompt.

**Free Apple ID limits:** the app stops launching after 7 days. Plug the phone in and press ⌘R again
to re-sign; your data stays on the phone. A free account can also have at most 3 sideloaded apps.

## Troubleshooting
- *"No such module 'GRDB'"* or package resolution errors: File → Packages → Reset Package Caches,
  or `rm -rf ~/Library/Developer/Xcode/DerivedData/NoopLite-*` and build again.
- *Signing errors:* check `DEVELOPMENT_TEAM` in `Config/Local.xcconfig`, re-run `xcodegen generate`.
- *"Untrusted Developer" on launch:* step 6.4 above.
- *Tests fail after pulling:* run them in the package folder again; package tests must pass before
  every commit (see [AGENTS.md](../AGENTS.md)).
