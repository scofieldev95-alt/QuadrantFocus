# QuadrantFocus

A small floating dial for macOS that has four quarters: music, a Pomodoro timer, what you're focusing on now, and break suggestions. You rotate the dial to bring one quarter into view.

## Build and run

You only need the Xcode Command Line Tools; full Xcode isn't required.

```bash
./build-app.sh
open build/QuadrantFocus.app
```

## Using the dial

- **Idle** (no timer running): the dial is a small dot. Hover over it to open the full dial.
- **Active**: you see one quarter. Hover to open the full dial.
- **Rotate**: scroll over the dial, drag around its edge, twist two fingers on the trackpad, click another quarter, or press ⌃⌥← / ⌃⌥→.
- **Centre button**: click it to start or pause the timer. Drag it to move the dial.
- **Menu-bar item**: change timer lengths and auto-start, set how see-through the dial is (Dial transparency), show or hide the dial, or quit.
- **⌃⌥P**: start or pause the timer from anywhere. **⌃⌥M**: play or pause music.

## Music

The Music quarter plays three kinds of noise (brown, pink and white) that are generated on your Mac, plus six internet radio stations: SomaFM's Groove Salad, Fluid, Drone Zone and Deep Space One, 0R Lo-Fi, and I Love Chillhop. Use ◀ and ▶ to switch sources and the speaker button to change the volume (low, medium or high). In the menu-bar item you can pick a source directly or turn on "Pause music during breaks".

## YouTube from Chrome

At the top of the Music quarter, tap **SOUNDS** or **YOUTUBE** to choose which one the quarter shows and controls. When a YouTube video (or YouTube Music) starts playing in Google Chrome, the quarter switches to YOUTUBE by itself. It shows the video title and buttons to restart, go to the next video, and play or pause. During an ad, a **Skip** button appears. Once YouTube offers to skip, pressing it jumps the ad to its end. Ads YouTube won't let you skip keep playing. In the menu-bar item you can also turn on **Skip YouTube ads automatically when possible**. The app never plays its own sound and YouTube at the same time: starting one pauses the other.

One-time setup:

1. When macOS asks "QuadrantFocus wants to control Google Chrome", click **Allow**. If you clicked Don't Allow, go to System Settings › Privacy & Security › Automation and turn on Google Chrome under QuadrantFocus.
2. In Chrome's menu bar, choose **View › Developer › Allow JavaScript from Apple Events**. Without this the dial still shows the video title, but it can't tell whether the video is playing and the buttons won't work.

QuadrantFocus only checks Chrome while it's open, and never opens Chrome itself.

## Now and Breaks

- **Now:** click the line under NOW to type what you're working on, and press Return when done. It clears at the start of each new day. The ring shows focus sessions finished today against your daily goal (8 by default; change it under "Daily goal" in the menu-bar item). The streak counts days in a row with at least one finished focus session.
- **Breaks:** shows a suggestion, such as stretching, resting your eyes, drinking water, walking or breathing. The shuffle button gives another idea, and **End** finishes a break early. When a break starts, the dial turns to Breaks by itself and turns back when focus starts again. The break notification includes the suggestion. To stop the dial turning, switch off "Turn to break ideas during breaks" in the menu-bar item.

## App icon

The icon is drawn by `Tools/make-icon.swift`. To change it, edit that file, then run these from the project folder:

```bash
swiftc -o /tmp/make-icon Tools/make-icon.swift && /tmp/make-icon
```

```bash
./build-app.sh
```

The first command writes `Resources/AppIcon.icns` and a preview image, `Resources/AppIcon-preview.png`. The second rebuilds the app with the new icon.
