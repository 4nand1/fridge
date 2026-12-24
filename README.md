<p align="center"><img src="icon.png" width="96" alt="Fridge icon"></p>
<h1 align="center">Fridge</h1>
<p align="center"><b>Your Downloads folder is a fridge. Files go stale.</b><br>
A free, open-source Mac menu bar app that shows what to keep and what to throw out.</p>
<p align="center"><img src="docs/demo.gif" width="400" alt="A fridge door swings open. Files from Downloads stand on glass shelves: Fresh, Eat soon, Gone stale and Freezer. Old files lose their colour, then one button throws out the stale ones."></p>

- **See age at a glance.** Files lose their colour as they get older. After 30 days (or 7, 14, 90) they are grey and stale.
- **Throw them out in one click.** Stale files go to the Trash, with Undo. Fridge never deletes anything and never cleans on its own.
- **Keep what matters.** Drag a file to the freezer and it keeps forever.

Drag any file straight out into a mail or a chat. Editing a file makes it fresh again.

## Install

Needs macOS 14 or later. Built for Apple silicon and Intel; not yet tested on an Intel Mac.

1. Download `Fridge.zip` from [Releases](../../releases) and unzip it.
2. Move `Fridge.app` to Applications and open it.
3. The app is not notarized, so macOS blocks it the first time: **System Settings → Privacy & Security → Open Anyway**.
4. Click **Open the fridge** and allow access to Downloads. macOS may ask again after an update.

No icon in a crowded menu bar? Open the app again and the fridge opens.

Or build it yourself with only the Command Line Tools: `./build.sh`

## Good to know

- Age counts from the day a file arrived in Downloads, or its last edit if that is later. For a folder, the newest file inside counts.
- Freezing adds a normal Finder tag called *Frozen*. Remove the tag and it thaws.
- Unfinished downloads and hidden files are left out.
- No network access, no account, no tracking, no dependencies.
- `Fridge.app/Contents/MacOS/Fridge --selftest` runs the checks in a temporary folder.

## Монголоор

Downloads хавтас чинь хөргөгч болно. Файлууд хуучрах тусам өнгөө алдаж, 30 хоноод муудна. Муудсаныг нэг товчоор Trash руу хаяна, буцааж болно. Хадгалах файлаа хөлдөөгчид чирж оруулбал муудахгүй. Цэс нь системийн хэлээр гарна.

MIT license.
