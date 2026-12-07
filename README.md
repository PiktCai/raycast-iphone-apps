# Raycast iPhone Apps

<img src="assets/mirroring-icon-balanced.png" alt="" width="72" height="72">

Find an iPhone app by name, alias, or bundle ID in Raycast and open it in iPhone Mirroring. The list includes apps that Spotlight’s system app directory identifies as iPhone apps. If the directory lists only the Mac version of an app, it stays out of the Raycast list.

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
3. Raycast displays the localized name and searches Spotlight using the registered name. The extension fills the Spotlight field directly, preserving your clipboard. It checks for a matching iPhone result before opening it.

The command follows your macOS language preferences and supports English, Simplified Chinese, and Traditional Chinese, with English as the fallback. The command name in Raycast search and its preference labels are in English.

### Show localized app names

If apps appear under internal names such as `MiHome`, select any mirrored app, press **⌘K**, and choose **Choose Mirror Folder** (简体中文「选择镜像资源目录」). Confirm the preselected `Placeholders-….noindex` folder. The list refreshes immediately.

The extension saves a read-only bookmark for that folder and reopens it on subsequent searches. You can leave Full Disk Access off. If macOS moves the folder or its permission expires, choose the folder again.

## Troubleshooting

- **The list is empty.** Finish pairing in iPhone Mirroring, enable **iPhone Apps** in **System Settings → Spotlight**, then choose **Refresh iPhone Apps** in Raycast.
- **Spotlight does not find an app.** Open Spotlight’s Apps view and check for an iPhone result. If it appears under another name, try **Launch with Alternate Name** in Raycast. If results arrive slowly, increase **Spotlight Result Delay**. When Spotlight cannot identify a unique match, open the app in iPhone Mirroring.

## Development

The Raycast command lives in `src/`. The Swift helper in `native/` reads synced app records and uses Spotlight to open the selected app. Run `bash native/tests/run.sh` to check localized names, catalog filtering, and result matching. Run `npm run build:native` after editing the helper and `npm run build` to validate the extension.

The optional `bash native/tests/spotlight-failure.sh` integration test opens Spotlight and checks that a failed search closes its panel. Run it on an idle Mac with Accessibility access and Spotlight closed.

[MIT License](LICENSE)
