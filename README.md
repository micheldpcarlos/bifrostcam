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
- A Mac with [OBS](https://obsproject.com) and adb:

  ```sh
  brew install --cask obs android-platform-tools
  ```

Only tested so far on a Moto G6 Plus with Android 9. Reports from other phones are welcome.

## Install the phone app

This builds the app, so it needs a JDK (17 or newer) and the Android SDK, with `ANDROID_HOME`
pointing to it. You can do it on any computer, once per phone.

```sh
git clone https://github.com/micheldpcarlos/bifrostcam.git
cd bifrostcam
./bifrostcam install
```

If it seems stuck, look at the phone: it may be waiting for you to answer a prompt.

## Use it

Plug in the phone, quit OBS if it is open, and run:

```sh
./bifrostcam
```

The first time, the phone asks you to allow the computer, and macOS asks you to allow the
OBS virtual camera in System Settings. Then choose **OBS Virtual Camera** in your video app.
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

The phone's screen dims after ten seconds to keep it cool. Tap it to brighten the preview. If
the picture is upside down, turn the phone the other way up.

BifrostCam adds its own profile and scene collection to OBS and doesn't change yours.

## Without OBS

`./bifrostcam --no-obs` serves H.264 in MPEG-TS at `tcp://127.0.0.1:4777`, one reader at a time:

```sh
ffplay -fflags nobuffer -f mpegts tcp://127.0.0.1:4777
```

## Licence

[MIT](LICENSE)
