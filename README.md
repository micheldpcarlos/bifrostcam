<p align="center"><img src="docs/logo.svg" width="128" alt=""></p>
<h1 align="center">BifrostCam</h1>
<p align="center">Use an old Android phone as a webcam on your Mac, over USB.</p>

In Norse mythology, Bifrost is the rainbow bridge between worlds. This one runs between a
phone's camera and a Mac: a small Android app encodes the video, `adb` carries it over the
cable, and OBS presents it as a webcam.

- 1080p at 30 fps, encoded by the phone's hardware
- No Wi-Fi, account, ads or watermark; the app has no internet permission
- The camera only runs while the computer is reading from it
- Reconnects when you unplug and replug the cable

It carries video only, so use a separate microphone.

## Requirements

- An Android phone, 8.1 or newer, with
  [USB debugging](https://developer.android.com/studio/debug/dev-options) turned on
- A Mac with [Homebrew](https://brew.sh)

Only tested so far on a Moto G6 Plus with Android 9. Reports from other phones are welcome.

## Set up the Mac

Do this on the Mac that will use the webcam:

```sh
brew install --cask obs android-platform-tools
git clone https://github.com/micheldpcarlos/bifrostcam.git
cd bifrostcam
```

## Install the phone app

Skip this if the phone already has BifrostCam. Plug in the phone and run this from the project
folder:

```sh
./bifrostcam install
```

This downloads the app from the
[latest release](https://github.com/micheldpcarlos/bifrostcam/releases/latest) and installs it.

If it seems stuck, look at the phone: it may be waiting for you to answer a prompt.

To build it from source instead, run `./bifrostcam install --build`. That needs a JDK (17 or newer)
and the Android SDK. Homebrew's `openjdk@17` and Android Studio's SDK are found by themselves; for
others, set `JAVA_HOME` and `ANDROID_HOME`.

## Use it

Plug in the phone, quit OBS if it is open, and run this from the project folder:

```sh
./bifrostcam
```

The first time:

1. The phone asks you to allow the computer. Tap **Allow**.
2. OBS may show a window about macOS permissions. BifrostCam needs none of them, so continue.
3. macOS asks you to allow the OBS virtual camera in System Settings. It starts by itself after
   that. If your video app shows the OBS logo instead of the phone, click **Start Virtual
   Camera** in OBS.

Then choose **OBS Virtual Camera** in your video app.
Press Ctrl-C to stop.

| Option | Default | |
|---|---|---|
| `--camera back\|front` | `back` | |
| `--size WIDTHxHEIGHT` | `1920x1080` | If the phone can't do it, its screen lists the sizes it can |
| `--fps N` | `30` | |
| `--bitrate MBPS` | `12` | |
| `--ev N` | `0` | Exposure compensation, such as `-1` or `0.5` |
| `--focus auto\|METRES` | `auto` | Lock focus at a distance, such as `0.6` |
| `--no-obs` | | Only forward the stream |

The phone shows the picture for ten seconds, then a dim black screen to keep it cool. Tap it to see
the picture again. If it is upside down, turn the phone the other way up.

BifrostCam adds its own profile and scene collection to OBS and doesn't change yours. It also
turns on OBS's WebSocket server, which it uses to start the virtual camera. Other computers on
your network can reach that server, but need the password OBS generates for it. You can turn it
off in OBS under **Tools > WebSocket Server Settings**; BifrostCam turns it on again the next
time it opens OBS.

## Menu bar app

Starts and stops the camera from the menu bar, with a settings window to adjust the picture while
you see it. It needs macOS 14 or newer. From the project folder:

```sh
mac/install.sh
```

This checks for what's missing, offers to install it with Homebrew, then builds the app and puts
it in Applications. Run it again to update. The phone needs its own app too, see
[above](#install-the-phone-app).

Open **Settings…** in the menu. macOS asks for camera access, to show the preview. To use the app
on another Mac, run the installer there: the app is only signed for the Mac that built it.

## Without OBS

`./bifrostcam --no-obs` serves H.264 in MPEG-TS at `tcp://127.0.0.1:4777`, one reader at a time:

```sh
ffplay -fflags nobuffer -f mpegts tcp://127.0.0.1:4777
```

## Licence

[MIT](LICENSE)
