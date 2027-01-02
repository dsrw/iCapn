# MIDI connections

The STD10 can send and receive MIDI in three ways: over USB, on its MIDI jacks, and over its wireless link. The rig's messages go out on all of them, and the pedal hears MIDI coming in on any of them. The settings for these live under Setup, **MIDI**.

<img class="screen" src="../images/pedal/midi-menu.png" alt="The MIDI menu: USB host mode, Thru: USB to USB, Thru: DIN and USB, Wireless, and Wireless ID.">

## USB to a computer

Out of the box, the USB port connects the pedal to a computer, phone or tablet. The pedal shows up as a USB MIDI device called iCap'n, and it needs no driver. The editor connects this way, and so do your music apps.

The pedal has two MIDI ports on its one USB connection:

- **iCap'n** is the main port. Connect your gear and your music apps to it. The rig's messages, MIDI clock, MIDI thru and the editor all use it.
- **iCap'n Controllers** is for a controller beside the pedal, such as a MiniLab 3 or a pad controller. The pedal sends the controller's pad colors and screen text here, and never on the main port. So a music app recording the pedal's main port doesn't record any of it.

In a host app such as AUM, Loopy Pro or Cubasis, route your controller to and from **iCap'n Controllers**, and your gear to and from **iCap'n**. The pedal hears a controller on either port, so a controller routed to the main port still plays. See [Controllers](controllers.html).

The pedal also has a USB serial port. You only need it for updating the firmware by hand. See [Updating the firmware](firmware.html).

## The MIDI jacks

The pedal's MIDI jacks send and receive ordinary MIDI, with no computer. The menus call them DIN.

On the STD10, the MIDI jacks and the wireless link share one connection inside the pedal. Whatever goes out on the MIDI jacks also goes out over the wireless link, and the pedal hears both on the same input.

## Wireless

The STD10 has a built-in radio that talks to PaintAudio's wireless receiver.

- **Wireless** turns the radio on and off. It's off to begin with.
- **Wireless ID** picks the channel, from 0 to 255. Pedals and receivers with the same ID hear each other. The receiver's own default is 8, and so is the pedal's.

## MIDI thru

MIDI thru passes messages from one input on to an output, so gear can be chained through the pedal.

- **Thru: USB to USB** sends what comes in on USB back out on USB. It echoes the main port only, never the Controllers port.
- **Thru: DIN and USB** passes what comes in on the MIDI jacks out over USB, and what comes in over USB out on the MIDI jacks.

Both are off to begin with. See [Tempo](tempo.html) for how thru treats MIDI clock.

## USB host mode

In USB host mode, the USB port drives a USB MIDI device directly, with no computer in between. The device can be a modeler such as the Sonicake Pocket Master, a synth, or any other class-compliant USB MIDI device. The pedal's MIDI goes to the device, and the device's MIDI comes into the pedal.

### Turning it on and off

There are two ways:

- **In the MIDI menu,** turn on **USB host mode**. The change takes effect when the pedal next starts. The menu says "Takes effect on restart" and offers **Restart now**.
- **At power-on,** hold footswitch 6 while the pedal powers up. Hold footswitch 1 instead to go back to connecting to a computer.

<img class="screen" src="../images/pedal/usb-host-restart.png" alt="The MIDI menu with USB host mode on: Takes effect on restart, and Restart now.">

The pedal remembers the choice from then on. Loading a rig or sending one from the editor never changes it.

**Footswitch 1 at power-on is the way back.** In USB host mode, no editor can reach the pedal, so you can't turn the mode off from the editor.

### What you see

When the pedal starts in USB host mode, it says so for a few seconds over the home screen, with the way back. A USB mark stays in the title bar, left of the battery. It's dim while no MIDI device is plugged in, and bright once one is.

<img class="screen" src="../images/pedal/gear-mode.png" alt="A box over the home screen: USB host mode, Off: hold FS1 at power-on. A USB symbol in the title bar.">

When you plug a device in, its name shows for a few seconds, and the log says "gear attached". The MIDI menu shows the device's name next to **Gear**, or "none". A device without MIDI shows "(not MIDI)".

Plug the device in before you start playing. The pedal pauses for about half a second while a device connects.

### What it can't do

- The pedal drives one device at a time, with no USB hub in between.
- The editor can't connect, and the pedal can't update its firmware, while it's in USB host mode.
- The Controllers port doesn't exist in USB host mode. What the pedal would send a controller goes to the device too.

### Powering the device

A USB host has to supply 5 V power to the device, and the stock STD10 can't. If your device has its own power, it may work with a plain cable. Otherwise, feed 5 V in along the way:

1. Plug a **USB-A female to USB-B male adapter** into the pedal's USB port.
2. Plug the data end of a **USB 2.0 Y cable** into the adapter. The Y cable has one USB-A female end and two USB-A male plugs, one for data and power and one for power only.
3. Plug the Y cable's power-only plug into a **USB charger**, 5 V and 1 A or more.
4. Connect the device with **its usual computer cable**, from the Y cable's female end to the device's USB port.

The charger then powers the device as a computer would. With the pedal's 9 V supply unplugged, the same 5 V powers the pedal too.

If the device still doesn't connect, plug it into a computer first and wait for it to connect there. Then move its cable over to the pedal.
