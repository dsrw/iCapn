# The Setup menu

The Setup menu holds everything you can change on the pedal itself. To open it, hold the encoder on the home screen for a second, until the ring with the gear fills up.

<img class="screen" src="../images/pedal/setup.png" alt="The Setup menu: Rig, MIDI, Display, System and Tuner.">

## Getting around

- **Turn** the encoder to move the highlight.
- **Press** to open the highlighted item, flip an on/off switch, or start changing a value.
- While a value is changing, it shows between arrows, like "< 90 >". **Turn** to change it, then **press** to keep it.
- **Hold** to go back one step. Let go and hold again to go back another step, until you reach the home screen.

An item with a ">" on the right opens another screen or asks a question. A gray line is a note. You can't highlight it.

<img class="screens" src="../images/pedal/rig-menu.png" alt="The Rig menu, titled with the rig's name: Controls, Pages, Groups, MIDI Teach, Palette, Footswitches, Status, MIDI log."><img class="screens" src="../images/pedal/hold-back.png" alt="Holding the encoder in the Rig menu: a ring with a back arrow fills counterclockwise.">

While a menu is open, the footswitches don't play and their LEDs go dark. Go back to the home screen to play.

Your changes are kept as you make them. There's no save step, and they survive a power cycle. If the editor is connected, your changes go back to it too. The editor waits to send anything new until you've finished in the menus.

## What's in it

The top of the menu has five items:

| Item | What's in it |
|---|---|
| **Rig** | Everything that belongs to the rig you're playing. The screen's title is the rig's name. |
| **MIDI** | The pedal's connections: USB host mode, MIDI thru, and wireless. See [MIDI connections](connections.html). |
| **Display** | The brightness and the battery meter. See [Pedal settings](settings.html). |
| **System** | Charging the battery, factory reset, and the hardware probe. See [Pedal settings](settings.html). |
| **Tuner** | Opens the tuner. See [The tuner](tuner.html). |

### Rig

<img class="screens" src="../images/pedal/rig-menu.png" alt="The top of the Rig menu."><img class="screens" src="../images/pedal/rig-menu-end.png" alt="The bottom of the Rig menu: Off brightness 10%, Encoder scroll log, Tempo 96 BPM, Boot message disabled, New rig, Save rig, Load rig.">

| Item | What it does |
|---|---|
| **Controls** | Sets up a footswitch, the encoder or an expression pedal. Press the switch, move the pedal, or press the encoder, and its settings open. A double-click lists every control. See [Footswitches](footswitches.html) and [Expression pedals](expression.html). |
| **Pages** | The rig's pages. See [Pages](pages.html). |
| **Groups** | The rig's radio groups. See [Groups](groups.html). |
| **MIDI Teach** | Sends the rig's messages one at a time, for teaching your gear with its MIDI learn. See below. |
| **Palette** | The rig's colors. See below. |
| **Footswitches** | Whether the home screen shows the switch labels. |
| **Status** | When the home screen shows the status: always, on change, or off. See [Playing](playing.html). |
| **MIDI log** | Which messages the home screen's log lists: received, sent, both, or off. |
| **Off brightness** | How bright a switch's LED is when it's off, for every switch that doesn't set its own. |
| **Encoder** | What turning the encoder does on the home screen: brightness, scroll log, send MIDI, or page. See [The encoder](encoder.html). |
| **Tempo** | The rig's tempo, and where it sends MIDI clock. See [Tempo](tempo.html). |
| **Boot message** | A message the rig sends when it starts. |
| **New rig** | Replaces this rig with the factory rig, after asking. |
| **Save rig**, **Load rig** | Keeps rigs on the pedal and brings them back. See [Saved rigs](saved_rigs.html). |

## Questions

Before anything that replaces or deletes something, the pedal asks. **No** is highlighted to begin with, so a stray press never says yes. Turn to **Yes** and press to go ahead. Holding the encoder cancels.

<img class="screen" src="../images/pedal/confirm-new-rig.png" alt="Start a new rig? The factory rig (iCap'n) takes this one's place: Save rig first to keep it. This pedal's own settings stay. Yes and No, with No highlighted.">

## Typing names

Labels, page names and group names use an on-screen keyboard. Turn to move to a letter and press to type it. **BKSP** deletes the last letter, and **DONE** keeps the name. Holding the encoder leaves without changing anything.

<img class="screen" src="../images/pedal/keyboard.png" alt="The Label keyboard with CRN typed: letters A to Z, digits, a dash, an underscore, a period and a space, then BKSP and DONE.">

## MIDI Teach

Most gear has a MIDI learn feature: you point at a control on the gear, and it learns whichever message arrives next. MIDI Teach makes that easy. It lists the rig's gear with how many messages each has. Pick one gear, or **All gear**, and the pedal walks through the messages one by one.

<img class="screens" src="../images/pedal/teach.png" alt="MIDI Teach: All gear 12, then each gear with its number of messages."><img class="screens" src="../images/pedal/teach-message.png" alt="MIDI Teach showing Clean, 1 of 12: Start MIDI learn on your gear, then send: CC 20 = 127, Channel 1. The bottom switches are DONE, SEND, and left and right arrows.">

For each message:

1. Start MIDI learn on your gear, on the control you want.
2. Press the encoder, or the **SEND** footswitch, to send the message. The gear learns it.
3. Turn the encoder, or use the arrow footswitches, to go to the next message.

The **DONE** footswitch, or holding the encoder, leaves MIDI Teach.

## The palette

The palette is the rig's list of colors, numbered from 1. Each switch's color is one of them. The palette shows every color, and the LEDs show the highlighted color while you look.

<img class="screen" src="../images/pedal/palette.png" alt="The palette: nine color tiles numbered 1 to 9, the first one outlined.">

Press a color to see it. **Hex** changes it by typing its hex code. The last color can be removed if no switch uses it. Colors are easier to pick in the editor, and they come back to the pedal with the rig.

## The boot message

The boot message is one message, a CC, a Program Change or a note, that the rig sends when it starts. Use it to set your gear to a known state, or to wake up a looper. Its screen has **Type**, where disabled means no message, then the channel, the number and the value.
