# USB to gear: the pedal as a USB host

The pedal's USB port runs one of two ways, chosen when it powers on and kept
until it restarts:

- **Computer** (the default): the pedal is a USB device, as it always was: a
  computer or the editor sees its MIDI ports (and a CDC serial): the main one,
  which the editor connects, mirrors the screen and updates the firmware over,
  and "iCap'n Controllers", the controllers' own traffic (CONTROLLERS.md,
  "Where it goes").
- **Gear**: the pedal is the USB host and drives one USB MIDI class-compliant
  device straight from its port (a modeler such as the Sonicake Pocket
  Master, a synth), with no computer between. Its MIDI out goes to the
  device; the device's MIDI comes in as USB MIDI in always has (the MIDI log,
  a rig's rules "hearing" it, MIDI thru). One port: what the computer mode
  sends on its Controllers port goes to the device too.

On the ESP32-S3 boards (`ESP32-S3.md`) gear mode is the same, on ESP-IDF's USB
host library, and the editor can still reach the pedal over Bluetooth.

## Choosing it

- **The setting**: MIDI, "USB host mode" (a toggle) on the pedal's menus, and
  "USB host mode" (a checkbox) in the editor's Settings: on is gear,
  off a computer (a pedal's own setting, `usb_role`, number 10 in SETTINGS frames:
  SYSEX.md). A change takes effect when the pedal next starts: the MIDI menu
  then says "Takes effect on restart" and offers **Restart now** (the config
  is saved first). An uploaded rig never changes it.
- **A switch held while powering on**, which also writes the setting, so
  later power-ons keep it:
  - **footswitch 1**: computer. This is the way back from gear mode, where no
    editor can reach the pedal.
  - **footswitch 6**: gear.
  - both: computer. A held switch's release afterwards plays nothing (that's
    so for any switch held at power-on).

  What the firmware did with switches held at power-on before this: nothing.
  The bootloader (`src/icap_boot.nim`) reads no switches; factory reset is a
  menu action; the ways to the ROM's BOOTSEL drive are the board's BOOTSEL
  pads, the 1200-baud touch on the CDC port (computer mode only) and a hard
  fault. (The stock MIDI Captain firmware's "hold a switch at power-on to
  mount the config drive" is gone with it.) A held switch only used to send
  its press on the first pass, which it no longer does.

## In gear mode

- The screen says so as it starts ("USB host mode / Off: hold FS1 at
  power-on", for 3 s over the home screen), and a USB mark stays in the
  title bar, left of the battery: dim while no MIDI device is attached,
  bright once one is (a device without MIDI leaves it dim). The log has "USB host mode" (with
  "FS6: host on" or "FS1: host off" when a held switch chose it).
- A device attached logs "gear attached" and shows its name (its USB product
  string, else `USB vid:pid`) over the home screen for 3 s; MIDI shows
  "Gear: <name>" (or "none", or "(not MIDI)"), and "Computer: hold FS1 at
  power-on". Taken away: "gear detached". A device without a MIDI interface:
  "gear: no MIDI".
- No editor, mirror or firmware updates: SysEx over USB is the device's own
  and isn't answered. The CDC serial (the hardware probe's report) isn't
  there either. The radio is as it was.
- Attaching a device holds the pedal up for about half a second (TinyUSB
  0.18 enumerates with blocking delays, 450 ms of debounce among them):
  attach the gear before playing.

## How it's built

- TinyUSB from the Pico SDK 2.1.1 (0.18.0) has both stacks; both are built in
  (`tinyusb_device` and `tinyusb_host`, `csource/tusb_config.h` with no fixed
  port role) and port 0 is started as one or the other at power-on
  (`tusb_init(0, &{.role})`, `csource/icap_midi_host.c`'s `icap_usb_init`,
  from `hal/pico/usb.nim`'s `usb_init`, from `IoApp.init` once the config's
  read: `hal.usb_start`).
- TinyUSB 0.18 has no MIDI host class (it came later), so
  `csource/icap_midi_host.c` is one, as an application class driver: the
  first MIDI Streaming interface (audio class, subclass 3, also inside an
  audio function's IAD), its bulk IN and OUT endpoints; MIDI in from USB-MIDI
  event packets (every cable) into a 512-byte stream ring the firmware reads
  each pass, the IN endpoint re-armed only with room (a device faster than the
  pedal is NAKed, nothing dropped); MIDI out made into packets on cable 0
  (running status, SysEx, real time), 64 queued, sent a transfer at a time.
  One device, no hub; a configuration descriptor up to 1 KB (an audio
  interface's alternate settings run long).
- Flash: +23 KB (710 → 733 KB of the 960 KB slot). RAM: +2.5 KB static
  (TinyUSB's host: its enumeration buffer, 1 KB, and its interrupt handler's
  code in RAM, 0.8 KB, the most of it), and in gear mode 0.9 KB more from the
  heap (the MIDI rings and the endpoints' buffers).
- The simulators have no USB: there gear mode starts no host stack (the
  emulator's MIDI ring stands in for the device, its SysEx unanswered), so
  `sim/usb_role_selftest.mjs` checks the choice, the screen, the setting kept
  from power-on to power-on and "Restart now", not a device. The MIDI host
  itself has run on no hardware yet.

## Hardware: what gear mode needs

A USB host must supply 5 V (VBUS) to the device; the pedal can't take it from
the port it's powering.

- **Power from the 9 V input.** The pedal has a 9 V DC jack: in gear mode
  VBUS comes from it, through a 5 V regulator and a **current-limited load
  switch** (500 mA, the AP2553 / TPS2051 class) onto the USB connector's
  VBUS. Not from USB (there's no computer) and not from the pedal's own
  battery, unless a board can boost it to 5 V.
- **The current limit is the protection.** A host can't tell a device not to
  draw: a device with a battery may try to charge from the port (the Pocket
  Master has a battery and a separate USB-C port for power and charging; its
  data port is the one that talks to phones and computers, and this one). The
  load switch caps it, and flags (or cuts) an overload, so the pedal isn't
  pulled down.
- **The enable pin**: the board descriptor's `usb_vbus_en` (models/board.nim,
  board.json's `"usb_vbus_en"`), driven high in gear mode only; `-1`
  (`TBD_PIN`, the STD10 today: there's no such switch on a stock unit) or
  `-2` (`NO_PIN`) and the HAL leaves it be. In computer mode it's driven low,
  so the switch stays off and the pedal never back-powers a computer.
- **The connector's role.** The STD10's port is a USB-B: no CC pins, no ID
  pin, nothing that says host or device (the role is the firmware's). A board
  with a USB-C port wired as a sink (Rd pull-downs on CC1/CC2) must look like
  a source as a host: Rp pull-ups on CC (56 kΩ to 5 V for default USB power),
  switched with the role (or a small CC controller), so a USB-C device turns
  its port on.
- **Without the switch: 5 V from outside.** A stock STD10 can try gear mode
  with VBUS injected by a charger, the pedal powered from it over USB (its 9 V
  unplugged: not fed twice). The chain: the pedal's USB-B ← a Micro-B female to
  USB-B male adapter ← a Micro-USB OTG cable with a power input (as for
  streaming sticks) ← a USB-A to USB-C cable → the device's data port. The A-to-C
  cable's C plug carries the Rp, so a USB-C device sees a host. (A USB-C OTG
  adapter with a power input, through a USB-C female to USB-B male adapter,
  may do it too, if it powers its device side without a phone's CC answering.)
  No hub: the driver doesn't take one.
- **Tried on hardware (2026-12-16): it works, with care.** A stock STD10 in
  gear mode drove a Pocket Master through plain cables (the pedal's USB-B to
  USB-A cable, an A female-to-female coupler, a USB-A to USB-C cable into its
  data port), but only some of the time. What was learned:
  - The Pocket Master's USB-C data port picks its role from the cable's C
    plug when it's plugged in: a plug with Rp (an A-to-C cable, as from a
    computer) makes it a device, which is what the pedal needs; one with Rd
    (a C-to-B cable) makes it the host, and its device side never starts.
  - Once its device side has started it keeps running across cable swaps
    until the Pocket Master restarts. So plugging it into a computer first
    (its charge port powered), then moving it to the pedal, worked three
    times in three.
  - It sends 5 V out of its data port only while its charge port is powered;
    that 5 V is what charges the pedal (the battery shows the bolt).
  - A powered USB-C OTG adapter (its C plug in the Pocket Master's data
    port) also connected reliably; a powered hub didn't (the driver takes no
    hub).
- **The Pocket Master** (as read on a Mac): full speed, 271-byte configuration
  (an audio function, then a MIDI Streaming interface on its own: bulk OUT
  0x03 and IN 0x82, 64 bytes, one jack each, cable 0), self-powered, 0 mA.
  After a module's CC it sends SysEx with the module (in the manual's order:
  Drive 2, Reverb 8) and its state, which the pedal could follow.
- Full speed (12 Mbit/s) only, which is what class-compliant MIDI devices use.

## Setting it up

> **Unverified.** This setup follows from what the Pocket Master showed, but
> nobody has tried it yet. The only way known to work so far is the fallback
> at the end of this section (connect the gear to a computer first).

On a stock STD10 the pedal can't power the gear, so 5 V comes from a charger
on the way. The setup:

1. **A USB-A female to USB-B male adapter** in the pedal's USB port (a
   "printer adapter").
2. **A USB 2.0 Y cable** (one USB-A female; two USB-A males: one carries data
   and power, the other only power) into the adapter by its data plug, and
   its power plug into a USB charger.
3. **The gear's own computer cable** (USB-A to whatever the gear has) from
   the Y cable's female end to the gear's data port.
4. Turn gear mode on: hold footswitch 6 while the pedal powers on (or the MIDI
   menu's "USB host mode"). The USB mark in the title bar is dim until the
   gear connects, then bright, and its name shows for a few seconds.

The charger's 5 V reaches the gear as a computer's would, and the gear's
cable has the Rp a USB-C device looks for, so it starts as a device. With
the pedal's 9 V unplugged, the same 5 V also powers the pedal.

If the gear still doesn't connect: plug it into a computer first (with its
charger on, for a Pocket Master), wait for it to connect there, then move
its cable to the pedal.

Parts (generic; any brand):

| Part | Notes |
|---|---|
| USB-A female to USB-B male adapter | "USB printer adapter", USB 2.0 |
| USB 2.0 Y cable, A female to 2 × A male | One plug data + power, one power only |
| USB charger, 5 V, 1 A or more | A phone charger |
| The gear's USB cable | USB-A to C (or Micro-B, B) as for a computer |

## Not done

- Gear that needs the host's 5 V, on a stock STD10 (no VBUS switch: VBUS
  from outside, above). Gear other than the Pocket Master is untried.
- A hub (several devices, or a powered hub to feed one), more than one MIDI
  device, or sending to a cable other than 0.
- Showing the attached device in the editor (it can't connect in gear mode).
