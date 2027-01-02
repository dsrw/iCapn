# Pages

Pages give the footswitches more than one job. Each page has its own setup for the footswitches and the encoder, and a switch moves the pedal from page to page. With three pages, the STD10's ten footswitches can do thirty things.

A controller beside the pedal, such as a MiniLab 3, can have pages of its own too. They work the same way, and they're described at the end of this page.

## The page tabs

The pedal's pages are tabs under its drawing. The tab that's lit is the page the pedal is on.

![The Band rig's three pages: Main, Effects, and Keys + DAW.](../images/editor/pages-tabs.png)

The editor's page is always the pedal's page. They move together:

- **Click a tab** to take the pedal to that page. The simulator, or a connected pedal, goes there at once, and the drawing shows that page's switches.
- **When the pedal changes page,** because a switch or the encoder moved it, the tabs follow.
- **Click the ✎ on a tab** to open the page's settings. You can also ⌘-click a tab (Ctrl-click on Windows). This opens the settings and leaves the pedal where it is.
- **Drag a tab** to change the order of the pages.

Here is the second page of the Band rig. The same footswitches have other jobs on it.

![The Effects page: the footswitches set up for effects.](../images/editor/pages-effects.png)

## Adding a page

A rig starts with a single page, and the tabs show just that one.

![A rig with one page, and the + to add another.](../images/editor/pages-one.png)

1. Click **+** after the tabs. A new page is added, and the pedal goes to it.
2. The new page's footswitches do nothing yet. Click each one to set it up for this page.
3. Give at least one switch on each page a step that goes to another page. Otherwise the pedal has no way to leave that page.

![A new page: its footswitches are empty, and the tabs warn that no switch leaves the page.](../images/editor/pages-added.png)

When you add the first extra page, everything the footswitches did so far becomes the first page's setup. The encoder does the same, unless it does one of the pedal's own jobs.

A red **!** on a tab means no switch on that page goes to another page. The page's settings say the same thing.

The pedal holds at most eight pages. A rig with more can't go to the pedal, and the ⚠ list in the top bar says so.

## Moving between pages

These steps change the page. You can put them on any footswitch, or in any other steps.

**Go to page:** Goes to the page you pick.

**Next page:** Goes to the next page, and from the last page back to the first.

**Previous page:** Goes to the page before, and from the first page around to the last.

A footswitch whose only step is one of these is a page switch. A Go to page switch is lit on its own page. See [Steps](steps.html) for adding steps.

The encoder can change pages too. In its panel, under **Turning it**, choose **Changes the page**. Turning it then goes to the next or previous page. See [Expression pedals and the encoder](expression.html).

Steps and conditions can also read the page. The Pedal's **Page** is the page the pedal is on, so an If… step or an LED can check it.

## A page's settings

Click the ✎ on a page's tab to open its settings.

![The Main page's settings.](../images/editor/pages-panel.png)

**Name:** The page's name, shown on its tab and on the pedal's status line.

**Footswitches and encoder:** What is set up on this page. Each one is a link to that switch on this page. A switch marked "global" is the same on every page.

**On page enter:** Steps that run whenever the pedal goes to this page. They don't run when the pedal starts up on this page. Use them to set your gear up for the page, for example to switch a modeler to another preset.

**Order:** **Earlier** and **Later** move the page. **Next page** follows this order. You can also drag the tabs.

**Delete this page:** Removes the page and everything set up on it. Undo brings it back.

![A new page's settings, with the warning that no switch leaves it.](../images/editor/pages-added-panel.png)

## Global controls

Each page has its own setup for the footswitches and the encoder. Sometimes you want a switch to do the same thing everywhere, such as a Next page switch or a tuner switch. Turn on **Global** in that switch's panel.

![Global on Footswitch 10, with its ⓘ open.](../images/editor/pages-global.png)

**Global on:** The switch does the same thing on every page. Every page takes the setup of the page you're on.

**Global off:** Each page has its own setup for this switch again. Each page gets back what it had before, or a copy of this page's setup if it had nothing.

On the drawing, a global switch says **All pages** under its name. On a page's settings, it's marked "global".

Some things are always the same on every page:

- **Expression pedals.** They have no Global setting, because they work the same on every page.
- **The encoder, when it does one of the pedal's own jobs.** Scrolling the MIDI log, setting the brightness and changing the page always work on every page.
- **A control that mirrors another.** A mirror works on every page. See [Controllers](controllers.html).

The encoder has its own **Global** setting for the other jobs, such as turning a gear knob.

## Pages on the pedal

You can add, rename, move and delete pages in the pedal's own Setup menu too. Changes made there come back to the editor with the rig. See [Pages](../pedal/pages.html) in the pedal's chapter.

## A controller's pages

A controller with pads and knobs, such as a MiniLab 3, has tabs under its own drawing. Its pages are separate from the pedal's, so the MiniLab can stay on one page while the pedal moves through its own.

![The MiniLab 3 with a second page added. Its tabs are under it.](../images/editor/pages-controller.png)

Its tabs work like the pedal's. Click **+** to add a page, click a tab to go there, and click the ✎ for the page's settings. Each page has its own setup for the pads, the knobs and the encoder. Faders work the same on every page, as expression pedals do on the pedal.

![A page of the MiniLab 3.](../images/editor/pages-controller-panel.png)

To change a controller's page from a step, use **Go to page**, **Next page** or **Previous page** and pick whose pages it moves. You can also use **Pick an option** on the controller's **Page**, or **Next option** and **Previous option**. Any control can change any controller's page, so one footswitch can move the pedal and the MiniLab together.

A controller's page has its own **On page enter** steps. They run whenever the controller goes to that page.
