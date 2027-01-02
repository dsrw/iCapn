# Rigs

A rig is everything the pedal does: the gear it controls, what each footswitch sends, the colors, the pages and the settings. You can keep as many rigs as you like and switch between them. The pedal plays one rig at a time.

## The rig menu

Click the rig's name in the top bar to open the rig menu.

![The rig menu: the Name field, Your rigs with a check beside the open rig, then + New rig, Duplicate, Delete this rig, the Examples and the File items.](../images/editor/rigs-menu.png)

The menu has these parts, from the top.

| Part | What it does |
| --- | --- |
| **Name** | The open rig's name. Type a new name to rename the rig. |
| **Your rigs** | Every rig you have. The open rig has a check mark. Click another rig to open it. |
| **+ New rig** | Makes a new, empty rig and opens it. |
| **Duplicate** | Makes a copy of the open rig, called "copy", and opens the copy. |
| **Delete this rig** | Deletes the open rig. |
| **Examples** | Opens a copy of an example rig. |
| **Open a file…** | Opens a rig file as a new rig. |
| **Save as a file** | Saves the open rig as a file on your computer. |

When you make a new rig, a copy or an example, and another rig already has that name, the editor adds a number to the new rig's name.

## Making a rig

Click **+ New rig**. The new rig is called My rig and is drawn for an STD10. It has no gear yet, and its footswitches do nothing.

![A new rig: no gear, and the STD10 drawing with its switches numbered 1 to 10 and both expression pedals unused.](../images/editor/rigs-new.png)

From here, you usually do these things.

1. If your pedal isn't an STD10, pick it in the menu beside **Cap'n**. [Devices](devices.html) explains the choices.
2. Click **+ Gear** and add the gear the pedal controls. See [Gear](gear.html).
3. Click a footswitch and give it something to do. See [Footswitches](footswitches.html).

To start from a rig you already have, open it and click **Duplicate** instead.

## The examples

The editor comes with five example rigs. Clicking one opens a copy, as a rig of your own. Change the copy as much as you like. The example itself stays as it was, so you can open it again later.

| Example | What it shows |
| --- | --- |
| **Band rig** | A rig with three pages, groups, and a keyboard and DAW beside the effects. |
| **Clovis Comet** | A complete rig for two amp simulators, a delay and a boost, with an Arturia MiniLab 3. |
| **Helix demo** | A rig for a Line 6 Helix. |
| **Snapshot groups** | Songs set up as groups. |
| **Loop modes** | A rig that uses If… and Else if. |

## Deleting a rig

To delete the open rig, click **Delete this rig**. To delete another rig, click the **×** at the end of its row in **Your rigs**.

After you delete a rig, a message at the bottom of the editor offers **Undo**. Click it to bring the rig back.

![The message "Deleted “My rig”." with an Undo button.](../images/editor/rigs-undo.png)

When you delete the open rig, the editor opens the rig you used before it. If it was your last rig, the editor starts a new one.

## Rigs on a connected pedal

The pedal can keep several rigs of its own. You load them on the pedal with Setup > Rig > Load rig. [Saved rigs](../pedal/saved_rigs.html) describes them.

While a pedal is connected, **Your rigs** lists the pedal's saved rigs together with the rigs in the editor. A rig that is in both places has one row. A note under a rig's name marks a rig that is in only one place.

**Only here:** The rig is in the editor, but not on the pedal.

**Only on the pedal:** The rig is on the pedal, but not in the editor. Click it to open it in the editor. The editor then keeps a copy, too.

**Only here (the pedal is full):** The pedal has no room left for this rig.

The pedal keeps a copy of the rig you have open. It doesn't copy your other rigs. If the pedal already has a different rig with the same name, the editor renames the copy on the pedal and tells you so.

### Deleting and removing

While the pedal is connected, deleting a rig deletes it in both places. **Delete this rig** then says "Here and on the pedal" under it. Undo brings the rig back in both places.

A rig that is in both places also has a **Remove from pedal** button. It deletes the pedal's copy only. The rig stays in the editor.

When the pedal is full, the menu says so. Remove a rig from the pedal to make room. The open rig then goes to the pedal.

<!-- TODO: no screenshot of the list with a connected pedal's rigs; it needs a pedal (or the simulator over a fake cable) connected while the shots are taken. -->

## Where rigs are kept

The web editor keeps your rigs in the browser, on that computer. Clearing the browser's site data deletes them. Use **Save as a file** to keep a copy of a rig somewhere safe, or to move it to another computer.

The app keeps each rig as a file in the iCap'n folder of your iCloud Drive. [The iPhone, iPad and Mac app](../apps/app.html) explains this.

## Undo and switching rigs

Undo takes back changes to the open rig only. When you open another rig, its undo history starts empty. So you can't undo a change you made before you switched rigs.
