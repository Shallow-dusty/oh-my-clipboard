# OhMyClipboard

[简体中文](README.md) · English

Press **⌃⌘V** to find text or screenshots you copied earlier. Click an item to copy it, or turn on **Paste on Click** to paste it back into the original window. OhMyClipboard uses SwiftUI and AppKit and keeps your history on your Mac.

<p align="center">
  <img src="docs/images/en-history.png" width="458" alt="History with a pinned note, a train photo, and a saved color">
</p>

## Build and try it

The app runs on macOS 26 or later. Building requires Xcode with the macOS 27.3 SDK or newer and an Apple Development identity. There are no third-party Swift dependencies.

```bash
git clone https://github.com/Shallow-dusty/oh-my-clipboard.git
cd oh-my-clipboard
./build.sh
open build/OhMyClipboard.app --args --preview
```

Demo mode uses generated examples and leaves the system clipboard alone. Quit the demo and open the app normally to choose **Start History** or **View Favorites Only**. To install, move the built app to your Applications folder. Quit the previous version before replacing it. This clears unsaved history. Pins and favorites survive the update.

The build script uses the only valid Apple Development identity in your keychain. If you have more than one, set `SIGN_IDENTITY` to the public fingerprint of the one you want. You can also run the source checks below without signing.

## Language and settings

The interface follows your preferred system languages by default. Open the gear menu, select **Open Settings… → Language**, and choose **System Default**, **English**, or **简体中文**. The change takes effect immediately. Clipboard contents, favorite names, and group names stay as you entered them.

If the menu bar icon is hidden, reopen the app from Finder or Launchpad to access settings. **All Options…** opens the menu with shortcut and paste preferences.

## Everyday controls

| Action | How |
|---|---|
| Open or dismiss | ⌃⌘V. Esc closes the current preview or editor, clears the search, then dismisses the panel. |
| Move the panel | Drag the top handle. The panel remembers its position. **Open Panel Near Pointer** forgets it and returns to opening near the pointer. |
| Use an item | Click, press Return, or press ⌘1–9. When Paste on Click is active, Option-click or choose **Copy Without Pasting** to copy only. |
| Switch views | ⌘L for List, ⌘R for Filmstrip, ⌘G for Favorites. |
| Preview | Hover over an image in List, press ⌘Y, or press Space with an empty search field. |
| Pin | Click the pin or press ⌘P to keep the item at the top of history. |
| Favorite | Click the bookmark or press ⌘D to save an item in Favorites. |

Hover over a row to see the pin, bookmark, and **…** menu. Active pins and bookmarks remain visible. The menu lets you name a favorite, add it to multiple groups, assign a shortcut, or delete it. A display name never changes the content that gets pasted.

## Favorite groups

Click **Groups** below the search field. Create an empty group, click the pencil to rename a group, or click the trash icon to delete it. Click a group name to open it. The count shows how many favorites belong to that group.

<p align="center">
  <img src="docs/images/en-groups.png" width="46%" alt="Manage Groups with item counts and rename and delete controls">
  <img src="docs/images/en-group-clear.png" width="46%" alt="Clear Group confirmation for Landscapes">
</p>

Use **… → Choose Groups** on a favorite to check one or more groups. For an ordinary item, **Save to a Favorites Group** also adds it to Favorites. **Remove from This Group** keeps the favorite and its other memberships. Empty groups remain available until you delete them.

Group names can contain 1–32 characters. A duplicate name never merges groups. Press Esc to cancel an edit.

| Action | What changes |
|---|---|
| Clear Group | Removes members of this group at the time the confirmation opened, even outside the search results. Keeps the empty group, all favorites, pins, names, shortcuts, and other memberships. |
| Delete Group | Removes only the group and its memberships. Keeps all favorites. |
| Clear Favorites | From All Favorites, removes favorites, names, memberships, and assigned shortcuts across all groups. Pins and empty groups remain. |
| Clear History | Removes ordinary items across all filters. Keeps pinned items, favorites, and the system clipboard. |

The confirmation defaults to Cancel. Use Tab to switch buttons, then Return or Space to confirm.

## Themes and layouts

Choose **Glass**, **Ticket**, or **Darkroom** under **Panel Theme**. All three use the same controls and shortcuts. Glass has Standard and Clear styles.

<p align="center">
  <img src="docs/images/en-film.png" width="560" alt="Filmstrip with four landscape images, each at its original aspect ratio">
</p>

In Favorites, choose Grid or Wheel in the filter bar. Grid runs left to right. Wheel starts at the top and runs clockwise. Both use the same ⌘1–9 positions. **Assign Favorites Shortcut** reserves a position on the first page of Favorites. Reassigning a shortcut keeps the previous favorite.

## Screenshots

Use ⌃⇧⌘4 to copy a selection, or set the macOS screenshot destination to Clipboard. A thumbnail appears in the lower-right corner for five seconds. Hover to keep it open. Up to five captures can stack.

Click to annotate with a pen, arrow, rectangle, or solid redaction. Click **…** to choose a screenshot, save it, pin it, or add it to Favorites. Drag the thumbnail into Finder or a file drop target to export the original PNG. The drag creates a private temporary copy. Cancelled drags remove it immediately. Successful drops keep it for one hour to allow asynchronous reads. If the app quits first, expired files are cleaned up on the next launch.

The app identifies screenshots using the PNG EXIF comment `Screenshot`. A tool that removes this tag may prevent the thumbnail from appearing. Copying a tagged screenshot again can show it again. Turn off **Show Screenshot Thumbnails** to keep recording without the popup.

## Paste and privacy

- The default action is Copy. **Paste on Click** requires macOS permission. On macOS 27.3 and later you can [limit control to selected apps](https://support.apple.com/en-us/149699). Before pasting, the app rechecks the process, window, and clipboard version. It never submits the input.
- **Paste Images into Pi with ⌃V in Ghostty** checks the default Pi window title. Custom titles, splits, and multiplexers can affect detection. Multiline text is copied only in recognized terminals.
- History is sampled about every 0.2 seconds. Copies replaced between checks can be missed. Ordinary history lives in memory, up to 100 items or 72 MiB. Text is limited to 512 KiB per item and PNG images to 12 MiB after conversion.
- Pins and favorites share a 256 MiB limit. They are stored **unencrypted** in `~/Library/Application Support/QuickPaste-Glass/favorites.plist`, with owner-only permissions and backup exclusion. Version 0.7.0 reads older files and saves the group catalog and items together on the first edit. Earlier versions cannot read the new format. Quit and back up the original file before upgrading if you plan to downgrade.
- The app does not upload content or add a login item. It filters known password managers and items marked as sensitive, temporary, or remote. Plain text can still contain secrets. Pause History before copying sensitive material. The system’s own clipboard history is managed separately.

## Checks

Run in a logged-in macOS session. Tests use generated samples, private pasteboards, and isolated storage. They do not send keys to other apps.

```bash
./check.sh --source-only --language en
./check.sh --source-only --language zh-Hans
./check.sh --timed-thumbnail-test  # after ./build.sh
```

The optional Pi check uses Node.js 24 and a local Pi installation. After the main checks, run `node --experimental-test-module-mocks Checks/Pi.mjs`. The [sample landscapes](Resources/Samples) were generated with OpenAI’s image generation tool.

[MIT License](LICENSE)
