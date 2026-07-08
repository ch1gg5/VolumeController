# VolumeController

A lightweight macOS menu bar app that lets you control the volume of **multiple audio output devices independently** — for example your MacBook's built-in speakers and a monitor's speakers — without switching which one is your active system output.

Unlike solutions like [BackgroundMusic](https://github.com/kyleneideck/BackgroundMusic), this app doesn't require installing a virtual audio driver or kernel/system extension. It talks directly to macOS's CoreAudio HAL to read and set the volume on each physical device.

## Features

- Lists every audio output device connected to your Mac
- Independent volume slider per device — adjust a non-default device's volume without switching to it
- Detects devices with no hardware volume control and tells you so, instead of showing a dead slider
- Lives entirely in the menu bar, no dock icon, no background driver

## Requirements

- macOS 13.0 (Ventura) or later
- Xcode 15+ (only if building from source)

## Installation

### Option A: Download the pre-built app

1. Go to the [Releases](../../releases) page and download the latest `VolumeController.app.zip`
2. Unzip it and drag `VolumeController.app` into `/Applications`
3. Since this app isn't notarized by Apple, the first launch will be blocked by Gatekeeper. Either:
   - Right-click the app → **Open** → confirm **Open** in the dialog, **or**
   - Run this in Terminal:
     ```bash
     xattr -cr /Applications/VolumeController.app
     ```
4. Launch it — look for a speaker icon in your menu bar (top right, near the clock)

### Option B: Build from source

1. Clone the repo:
   ```bash
   git clone https://github.com/ch1gg5/VolumeController.git
   cd VolumeController
   ```
2. Open `VolumeController.xcodeproj` in Xcode
3. Select the target → **General** tab → confirm CoreAudio.framework and AudioToolbox.framework are linked
4. `Cmd+R` to run directly, or **Product → Archive** to build a distributable `.app`

## Usage

1. Click the speaker icon in the menu bar
2. Each connected output device is listed with its own slider
3. Move a slider to change that device's volume, regardless of which device macOS currently treats as the default output
4. If you want two devices playing simultaneously, set up a **Multi-Output Device** in **Audio MIDI Setup** (combine the devices, set it as your system output) — this app then lets you balance the volume between them independently

## How it works

The app queries `kAudioHardwarePropertyDevices` to enumerate all connected audio devices, filters to those with output streams, and reads/writes `kAudioDevicePropertyVolumeScalar` on each device directly via CoreAudio's `AudioObjectGetPropertyData` / `AudioObjectSetPropertyData`. Because this happens against a specific `AudioDeviceID` rather than "the current output," it works even for devices that aren't currently selected as the system default.

**Limitation:** not every audio device exposes a hardware volume control to CoreAudio — this is common on HDMI/DisplayPort-connected monitor speakers. For those, this app can't help; a proper fix requires a virtual audio driver that applies software gain before the signal reaches the device (similar in spirit to how BackgroundMusic works).

## License

MIT
