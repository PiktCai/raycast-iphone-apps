# Raycast iPhone Apps

<img src="assets/mirroring-icon-balanced.png" alt="" width="72" height="72">

Search the iPhone apps synced to your Mac and open them in iPhone Mirroring from Raycast. Search by app name, Chinese or English alias, or bundle ID.

## Install

You need Raycast, Node.js 22.22.2 or newer, and a Mac with [iPhone Mirroring set up](https://support.apple.com/en-us/120421). The bundled helper targets Apple silicon and macOS 27.2 or newer. To try another supported Mac or macOS version, rebuild the helper locally with the Xcode Command Line Tools. The extension uses private macOS interfaces, so compatibility can vary by release.

```sh
git clone https://github.com/PiktCai/raycast-iphone-apps.git
cd raycast-iphone-apps
npm ci
npm run dev
```

If you need to rebuild the helper, run `npm run build:native` before starting Raycast development mode.

## Use

1. Open **Search iPhone Apps** in Raycast.
2. Search for an app and press Return. Grant Raycast **Accessibility** access in **System Settings → Privacy & Security** when prompted so the extension can select a result in Spotlight.
3. If Spotlight indexes the app under a different name, try **Launch with Alternate Name** from the action menu.

## Troubleshooting

- **The list is empty.** Open iPhone Mirroring once to finish pairing, then choose **Refresh iPhone Apps**.
- **Some names show in English.** The extension reads localized names from the mirrored app files. If macOS blocks Raycast from reading those files, the list uses the names registered with macOS. Where available, you can [grant access to the specific folder](https://support.apple.com/en-us/149699), then reopen the command.
- **Spotlight does not find an app.** Try increasing **Spotlight Result Delay** in the extension preferences if results arrive slowly.

## Development

The Raycast command lives in `src/`. The Swift helper in `native/` reads synced app records and uses Spotlight to open the selected app. Run the helper's metadata tests with `bash native/tests/run.sh` and build the extension with `npm run build`.

[MIT License](LICENSE)
