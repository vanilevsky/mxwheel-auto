# MXWheel Auto

MXWheel Auto is a small macOS utility for the Logitech MX Master 3 for Mac over Bluetooth. It reverses the main wheel independently of the macOS Natural Scrolling setting and opens Mission Control when you press the gesture button under your thumb. It talks directly to the mouse using HID++ and runs as a per-user launch agent.

## Requirements

- Logitech MX Master 3 for Mac connected over Bluetooth (vendor ID `046d`, product ID `b023`)
- macOS with the Xcode Command Line Tools installed
- Input Monitoring permission for MXWheel Auto

The wheel, button, and launch agent were verified on macOS 27.2 with this model.

## Install

Build and install the app from your signed-in macOS account.

```sh
git clone https://github.com/vanilevsky/mxwheel-auto.git
cd mxwheel-auto
sh build.sh
mkdir -p "$HOME/Applications"
ditto "build/MXWheel Auto.app" "$HOME/Applications/MXWheel Auto.app"
open -n -g "$HOME/Applications/MXWheel Auto.app" --args --authorize
```

In **System Settings → Privacy & Security → Input Monitoring**, enable **MXWheel Auto**. If it is missing, add the app from your `~/Applications` folder. Then start the agent.

```sh
sh enable.sh
```

Scroll with the main wheel to check the direction, then press the bottom thumb button to open Mission Control. The agent starts at login and reapplies the mouse settings when the Bluetooth device attaches or the Mac wakes.

## Check and troubleshoot

```sh
launchctl print "gui/$(id -u)/local.mxwheel.auto"
/usr/bin/log show --last 10m --style compact --predicate 'subsystem == "local.mxwheel.auto"'
```

Look for `Vertical wheel inversion confirmed` and `Thumb button diversion confirmed` after startup. A button press produces `Thumb button pressed` followed by `Mission Control opened`. The latter records a successful launch request.

The build is signed ad hoc by default. If you have an Apple Development signing identity, set `MXWHEEL_SIGN_IDENTITY` to its name or hash when running `sh build.sh`. Use the same identity for subsequent builds so macOS can recognize the application across updates. Run `security find-identity -v -p codesigning` to list the identities available on your Mac.

If macOS retains an Input Monitoring approval for an older signature, run `tccutil reset ListenEvent local.mxwheel.auto` and grant access to the installed app again. Restart the agent with `launchctl kickstart -k "gui/$(id -u)/local.mxwheel.auto"`.

## Disable or update

With the mouse connected and Input Monitoring enabled, run `sh disable.sh` to stop the agent, restore the wheel's default direction, and release the thumb button. You can then remove the app from `~/Applications` or repeat the installation steps to update it.

## Development

`sh build.sh` compiles the Objective-C application, verifies its signature, and tests wheel mode selection and gesture button report handling. The resulting app is in `build/`.

- [HID++ high-resolution wheel protocol (0x2121)](https://lekensteyn.nl/files/logitech/x2121_hires_wheel.pdf)
- [HID++ special keys and mouse buttons protocol (0x1b04)](https://lekensteyn.nl/files/logitech/x1b04_specialkeysmsebuttons.html)
