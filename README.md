<p align="center"><img src="Resources/AppIcon-1024.png" width="128" alt="Glyde icon"></p>

<h1 align="center">Glyde</h1>

<p align="center">Hold a key and your MacBook trackpad becomes a control pad.<br>Free and open source, for everyone.</p>

<p align="center"><a href="https://github.com/aanuj-guptaa/glyde/releases/latest/download/Glyde.dmg"><b>Download Glyde for Mac</b></a> · <a href="https://aanuj-guptaa.github.io/glyde/">Website</a></p>

---

While you hold **Right ⌘** (or any key you pick), your trackpad is split into parts:

- **Edges** are sliders: volume, brightness, keyboard light, or scroll, zoom, switch tabs and undo by sliding.
- **The top** is a row of up to 8 buttons: music controls, Mission Control, screenshots, copy and paste, any keyboard shortcut, open an app or a website, run a Shortcut.
- **The middle** is a normal click, or a place to draw shapes (a circle, a tick, a Z, swipes) that run actions.

Let go of the key and it's a normal trackpad again. Two or more fingers always keep doing what they usually do.

Every app can have its own layout, and there are 23 ready-made layouts for apps like Safari, Chrome, Zoom, Slack, VS Code and Figma. Layouts can be shared as `.glyde` files.

## Requirements

- A Mac with Apple silicon (M1 or newer). Intel Macs are planned for a future version.
- macOS 14 Sonoma or later.

## Opening it the first time

Glyde isn't signed with an Apple developer account yet, so your Mac asks you to confirm it once:

1. Open `Glyde.dmg` and drag Glyde onto Applications. Open it from Applications.
2. If your Mac says it can't check Glyde, click **Done**, then go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to Glyde. (On macOS 14 you can instead right-click Glyde and choose **Open**.)
3. The welcome window shows how to allow **Accessibility**, which Glyde needs to keep the pointer still and press keys for you.

**Updating:** Glyde offers new versions itself (see Updates below), or run the install command again. Your layouts stay. You'll need to switch Glyde on again in Accessibility after updating.

## Privacy

Glyde has no account and no analytics, and all of its code is here for anyone to check. Touches are read as they happen and never saved. The only thing it does online is ask GitHub whether there's a new version (a few times a day), which you can turn off in Settings → General.

## Updates

When a new version is out, Glyde shows a notification. Click it to see what's new, then **Update and Reopen**.

## Building from source

Needs the Xcode Command Line Tools (`xcode-select --install`); Xcode itself isn't required.

```sh
./build.sh --run     # builds build/Glyde.app and opens it
./release.sh         # makes build/release/Glyde.dmg
```

The app's name, version and IDs are in `config.sh`. The app icon is drawn by `Resources/make-icon.swift`.

Glyde reads the trackpad through macOS's private MultitouchSupport framework, so it can't be on the Mac App Store.

## Contributing

Bug reports, ideas and layouts are welcome: open an issue, or email the address on the [website](https://aanuj-guptaa.github.io/glyde/#feedback). Pull requests are welcome too.

## License

[MIT](LICENSE). You can use, change and share the code freely; keep the copyright notice.
