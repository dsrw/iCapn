# The iPhone, iPad and Mac app

The iCap'n app is the editor, made for iPhone, iPad and Mac. Everything in the editor chapters works the same way in the app. What's different is around it: a native toolbar, the panel, where your rigs are kept, and how messages appear.

<!-- TODO: screenshot from the app: the app on an iPad, a rig open, the panel at the right. -->

## The toolbar

The app's toolbar does the work of the browser editor's top bar.

| In the toolbar | What it does |
|---|---|
| The rig's name | A menu of your rigs, with **Rename**, **New**, **Duplicate**, **Delete**, **Examples**, **Open a file** and **Save as a file**. |
| Undo and Redo | Take back a change, or make it again. |
| **Connect** | Connects to a pedal over USB. Once connected, it's a menu with **Update** and **Disconnect**. |
| Select and Play | The editor's two modes. See [A tour of the editor](../editor/tour.html). |
| **+** | Adds a **Group** or **Gear**. |
| **⚠** | Lists what keeps parts of the rig from the pedal. It appears only when there's something to list. |
| The panel button | Shows or hides the panel. |

On an iPhone, Undo, Redo, Select and Play, and **+** move to a toolbar at the bottom of the screen.

While you're picking something, such as gear for a step, the toolbar shows what to pick in place of the title. **Cancel** stops picking. While you choose gear for a group, the button is **Done**.

## The panel

The panel shows whatever you've selected, as in the browser.

- **On an iPad or a Mac,** the panel is a column at the right. It slides in when you select something.
- **On an iPhone,** the panel is a sheet that rises from the bottom. At half height, you can still use the pedal above it. Drag the sheet's top bar up for full height, or down to close it.

<!-- TODO: screenshot from the app: an iPhone with the panel as a sheet at half height. -->

Dragging inside the sheet scrolls it. Dragging on the pedal's screen turns the encoder.

## Messages

**A problem** appears as an alert. It says what went wrong, and what you can do about it.

**A status,** such as "Connected. This rig was sent to the pedal.", rises above the toolbar for a moment. If it has **Undo**, tap it to take the change back. Swipe down to put it away.

## Your rigs are files

In the app, each rig is a file in iCloud Drive. The files are in the **iCap'n** folder, which you can open in the Files app on an iPhone or iPad, and in the Finder on a Mac. Each file is named after its rig.

Because the rigs are in iCloud Drive, they're on every device signed in to the same Apple Account. A rig you change on your iPad is changed on your Mac too. The iCap'n plugin uses the same rigs.

**Renaming a rig** renames its file. If another rig already has the name, the new one gets a number, such as "Verse 2".

**Adding a rig by hand** works too. Copy a rig file into the iCap'n folder, and it appears in the app's list.

**If you changed a rig on two devices while one was offline,** iCloud keeps both. The newer change stays as the rig, and the other appears beside it as "‹name› (from ‹device›)". Nothing is lost. Delete whichever one you don't want.

**Without iCloud,** the rigs are kept on the device itself. The app and the iCap'n plugin still share them there, but they don't appear in Files.

**Save as a file** and **Open a file** in the rig menu are for passing a rig to someone, or opening one someone sent you.

## Connecting a pedal over USB

Plug the pedal into the iPhone, iPad or Mac with a USB cable, then tap **Connect**.

<!-- TODO: say which adapter an iPhone or iPad with a Lightning port needs, once the app has been used with a pedal that way. -->

Once it's connected, everything works as in the browser. Changes go to the pedal as you make them, and a change on the pedal comes back to the app. See [Connecting a pedal](../editor/connecting.html).

While a pedal is connected, the rig menu lists the pedal's saved rigs with yours. A rig that's only in one place is marked **Only here** or **Only on the pedal**. **Remove from pedal** deletes the open rig from the pedal and keeps your file.

The app can also update the pedal's firmware, as the browser editor does. **Update** is in the Connect menu when the pedal needs it.

## With a host app at the same time

The app can run beside a host such as AUM or Cubasis. On an iPad, use Split View. On an iPhone, switch between the two apps. The app edits the pedal while the host plays through it.
