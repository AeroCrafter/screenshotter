# FAQ & Troubleshooting

### Screenshots are blank or only show the wallpaper
macOS has not granted Screen Recording permission. Open System Settings ▸ Privacy & Security ▸ Screen & System Audio
Recording, turn on **Screenshotter**, then quit and reopen it (menu bar icon ▸ Quit, then launch again). macOS only
applies the permission after a restart of the app.

### macOS keeps asking me to allow screen recording again
Recent macOS versions periodically ask you to confirm apps that capture the screen. Choose **Allow**. If you build
from source, run `make bootstrap` so builds are signed with your development certificate — ad-hoc signed builds look
like a new app to macOS after every build.

### The shortcut does nothing
Another app may own the same shortcut (macOS uses ⌘⇧3/4/5 for its own screenshots). Pick a different one in
Settings ▸ Capture. Shortcuts are global and do not need Accessibility permission.

### Can I use Screenshotter instead of the built-in ⌘⇧4?
Yes. Disable the macOS shortcuts in System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Screenshots, then assign
⌘⇧4 to "Capture area" in Screenshotter's settings.

### Where are my screenshots?
Saved files go to the folder in Settings ▸ Output (Desktop by default). Every capture is also kept in the local
history (menu bar icon ▸ Capture History…) unless you turn history off.

### Scrolling capture says "Scrolled too fast"
Scroll back up a little until the message disappears, then continue more slowly. Content that changes on its own
(videos, animations) inside the selected area can also confuse stitching — select only the scrolling part.

### Text recognition is slow the first time, or less accurate after that
The first recognition loads Apple's on-device language models, which can take a while once. Later recognitions are
instant. On some macOS releases Apple's accurate recognizer only works once per app session; Screenshotter then
switches to the fast recognizer automatically, which is instant but less accurate for accented characters. Quitting
and reopening Screenshotter restores the accurate recognizer for the next recognition.

### Does Screenshotter upload anything?
No. See [PRIVACY.md](../PRIVACY.md). The only network request is the optional update check.

### How do I uninstall?
`brew uninstall --cask --zap screenshotter`, or drag the app to the Trash and delete
`~/Library/Application Support/Screenshotter`.
