# Privacy

Screenshotter is built to keep your screen content private.

- **No uploads.** Screenshots are never sent anywhere. There is no cloud feature.
- **No accounts, analytics or telemetry.** The app does not collect usage data or crash reports.
- **Local storage only.**
  - Saved screenshots go to the folder you choose (Desktop by default).
  - Capture history lives in `~/Library/Application Support/Screenshotter/History` and can be limited or cleared in
    Settings ▸ History.
  - Unsaved editor work is autosaved to `~/Library/Application Support/Screenshotter/Autosave` and deleted when you
    close the editor.
  - Preferences are stored in the app's user defaults.
- **Text recognition runs on device** using Apple's Vision framework.
- **The only network request** is the Sparkle update check (`appcast.xml` on GitHub Pages, and the release download
  from GitHub when you install an update). It sends the standard Sparkle request with the app version and macOS
  version — no personal data. Turn it off in Settings ▸ Updates. Development builds contain no update feed and never
  connect to the network.
- **Permissions.** Screen Recording is required by macOS to capture the screen. Screenshotter does not request
  Accessibility, camera, microphone or location access.
