# EdgeGlide

EdgeGlide is a macOS menu bar app that adjusts display brightness and volume from the edges of your MacBook trackpad. It works while you use other apps.

## Usage

Allow EdgeGlide in **System Settings → Privacy & Security → Accessibility** (called **Device Control and Data Access** on newer versions of macOS). This lets EdgeGlide block scrolling during an edge swipe. If you just granted permission, open the EdgeGlide menu to recheck it.

1. Open `EdgeGlide.app`, or click its menu bar icon if it is already running.
2. Place **two fingers** near the same edge of the trackpad. Swipe up to increase the level or down to decrease it. A Liquid Glass meter appears at the side of the screen. The pointer stays in place, and the window underneath it stops scrolling until the swipe ends.
   - **Left edge** adjusts the built-in display brightness.
   - **Right edge** adjusts the volume of the audio output device macOS is using.
   - The brightness meter uses amber segments with a soft glow. The volume meter uses a copper wave across its tick marks and a percentage readout that follows the current level.
   - Keep swiping at 0% or 100% and the meter stretches with the swipe. It springs back when you pause or lift your fingers.
3. Use the menu bar icon to pause gestures, swap the edges, or manage the login setting. If EdgeGlide is missing from the login list, add `EdgeGlide.app` in **System Settings → General → Login Items → Open at Login**.

## Build

You need Xcode or Command Line Tools with the macOS 26 SDK or later. EdgeGlide runs on macOS 13 or later and uses Liquid Glass on macOS 26 or later. Run this command from the project folder to build `EdgeGlide.app`.

```sh
./build.sh
```

If you have a local code-signing certificate, set `EDGEGLIDE_SIGN_IDENTITY` to its name or ID when building. Reusing the same certificate helps macOS retain permissions across updates.

EdgeGlide supports the built-in MacBook trackpad and display. Volume control works with output devices that let macOS adjust their volume. EdgeGlide uses private macOS frameworks to read finger positions and adjust brightness. Changes to those frameworks may require an EdgeGlide update.

Maintained by [HopeZaa](https://github.com/HopeZaa).
