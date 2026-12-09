<p align="center"><img src="qol.koplugin/logo.svg" alt="QoL by Vai" width="200"></p>

# QoL by Vai

Quality-of-life extras for KOReader that leave the interface alone, so they
work next to **SimpleUI**, **ZenOS** or **Project: Title**.

<table>
  <tr>
    <td align="center"><img src="QoL_WD.png" alt="Wi-Fi drop window with address, PIN and QR code button" width="260"></td>
    <td align="center"><img src="QoL_USB.png" alt="USB prompt over the SimpleUI home screen" width="260"></td>
    <td align="center"><img src="QoL_QS.png" alt="The QoL tab in KOReader's top menu" width="260"></td>
  </tr>
  <tr>
    <td align="center"><sub>Wi-Fi drop: send books from your phone</sub></td>
    <td align="center"><sub>USB prompt, next to SimpleUI</sub></td>
    <td align="center"><sub>Everything in one QoL tab</sub></td>
  </tr>
</table>

<sub>All screenshots taken from a phone with QoL's own screenshot button.</sub>

## Features

Everything lives in its own **QoL tab** in KOReader's top menu bar (the heart icon), in the file browser and while reading. Turn on *Also show these in KOReader's own menus* in that tab to also list them in Settings and Tools, at the places shown below.

| Feature | Also in | What it does |
|---|---|---|
| **Speed profile** | Settings | One switch for a snappier e-reader: fewer full refreshes, publisher styles off for new books, rarely used plugins off, fast list view in the file browser*. Turning it off restores your exact previous settings. |
| **Wi-Fi drop** | Settings → Network | Shows an address, a 4-digit PIN and a QR code. Scan the QR with your phone to sign in instantly, or open the address in any browser on the same Wi-Fi, to upload or delete books. Stops by itself after 10 idle minutes or when the device sleeps. A **transfer log** keeps the last 30 books added or removed (on the device and on the page). |
| **Screenshots** | | Take a screenshot from the Wi-Fi drop page on your phone (now or after 3–10 seconds) and download it right there. The page also lists screenshots taken with KOReader's own gesture (two-finger diagonal swipe) and, on a Kindle, the native ones. The QoL tab has a list to view or delete them on the device. |
| **Automatic Wi-Fi** | | Off by default; switch it on in the QoL tab. Wi-Fi stays on only while something needs it, like in Verso. Wi-Fi drop keeps it on while it runs and Wi-Fi goes off 3 minutes after drop stops. Wi-Fi you turn on yourself stays on until the reader sleeps. Sleep turns it off at once, so it doesn't drain the battery overnight. |
| **USB exit prompt** | Settings → Device | Kindle only. When plugged into a computer, offers to exit KOReader so the Kindle shows up as a USB drive. Never shown while asleep. If it shows up on a wall charger, use **Teach USB detection**: plug into a wall charger, then a computer, and QoL learns the difference on your model. |
| **Lockdown** | Tools → Focus & lighting | Reading only for 30 min / 1 h / 2 h. Wi-Fi stays off (and goes off again if anything turns it on); ending early asks first. |
| **Incognito** | Tools → Focus & lighting | No history or reading statistics for 1 / 2 / 4 h. Your statistics setting comes back afterwards, even across restarts. |
| **Lighting schedule** | Tools → Focus & lighting | Saves a "day" and an "evening" light (brightness, warmth, night mode) and switches at the times you set. Never overrides changes you make in between. |
| **Declutter plugins** | Tools → More tools | Every plugin on one screen with a note on what it's for; one tap switches off the ones most people don't use. Undo restores only what QoL switched off. |

\* With ZenOS or Project: Title installed and enabled, the speed profile leaves the
library view to them and changes everything else.

## Actions

For gestures (Settings → Taps and gestures → Gesture manager), SimpleUI quick
actions or ZenOS controls:

- QoL: Wi-Fi drop
- QoL: Lockdown 1 hour
- QoL: Incognito 2 hours
- QoL: Speed profile on/off

## Install

1. Download this repository and copy the `qol.koplugin` folder into KOReader's
   `plugins` folder:
   - Kindle: `koreader/plugins/`
   - Kobo: `.adds/koreader/plugins/`
   - Android: `koreader/plugins/` in internal storage
2. Restart KOReader.

## Wi-Fi drop security

- A new random 4-digit PIN every time it starts; 5 wrong PINs lock it for a minute.
- The QR code carries the PIN after `#`, which browsers never send over the
  network; the page removes it from the address bar after signing in.
- Every change needs a custom request header, so other web pages can't drive it.
- Uploads only accept book file types and can't leave your home folder.
- Uploads are saved atomically (a book only appears once it has fully
  arrived, so a dropped connection never leaves a broken file behind).
- Screenshots can only be read from the screenshot folder (and, on a Kindle,
  `screenshot_*.png` files in the drive root).
- Nothing is reachable outside your local network unless you forward the port
  yourself.

## Compatibility

- QoL by Vai adds entries to KOReader's own menus and never patches screens, bars,
  pop-ups or swipes. Its pop-ups are standard KOReader ones, so UI plugins that
  restyle pop-ups (like ZenOS) style these too.
- Declutter never suggests switching off SimpleUI, ZenOS or Project: Title.

## Thanks

- The **KOReader** developers, for the reader this is built on.
- **SimpleUI**, **ZenOS** and **Project: Title**, for showing how much a plugin
  can do for KOReader's look and feel. QoL by Vai is meant to sit next to them.
- **Verso**, whose fast USB-free workflow on Kindle gave me the idea for Wi-Fi drop
  and Automatic Wi-Fi.
