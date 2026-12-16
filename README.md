<p align="center"><img src="docs/logo.svg" width="128" alt=""></p>
<h1 align="center">BifrostCam</h1>
<p align="center">Use an old Android phone as a webcam on your Mac, over USB.</p>

In Norse mythology, Bifrost is the rainbow bridge between worlds. This one runs between a
phone's camera and a Mac: a small Android app encodes the video, `adb` carries it over the
cable, and OBS presents it as a webcam.

- 1080p at up to 60 fps, encoded by the phone's hardware
- No Wi-Fi, account, ads or watermark; the app has no internet permission
- The camera only runs while the computer is reading from it
- Reconnects when you unplug and replug the cable

It carries video only, so use a separate microphone.

## Requirements

- An Android phone, 8.1 or newer, with
  [USB debugging](https://developer.android.com/studio/debug/dev-options) turned on
- A Mac with macOS 14 or newer and [Homebrew](https://brew.sh)

Only tested so far on a Moto G6 Plus with Android 9. Reports from other phones are welcome.

## Set up

Plug in the phone, unlock it, and run this on the Mac that will use the webcam:

```sh
git clone https://github.com/micheldpcarlos/bifrostcam.git
cd bifrostcam
mac/install.sh
```

The installer checks for OBS and `adb`, offers to install what's missing, builds the menu bar app
and puts it in Applications. If the phone doesn't have its app yet, it offers to install that too.

When the phone asks to allow the computer, tap **Allow**. If the installer didn't offer the phone
app, for example because the phone wasn't allowed yet, run `./bifrostcam install`.

## Use it

1. Click the camera icon in the menu bar, then **Start Camera**. This opens OBS, which has to stay
   open while you use the camera.
2. Choose **OBS Virtual Camera** in your video app.
3. Choose **Stop Camera** when you're done. OBS stays open so the next start is quick. Quitting
   BifrostCam closes it too, unless you opened OBS yourself or it's recording or streaming.

**Settings…** has a preview and the controls. Saturation, contrast and brightness are adjusted by
OBS on the Mac, so they change at once and add no delay. Changing anything on the phone, such as
exposure, focus, resolution or the camera, pauses the picture for a moment. You can also switch
between the back and front camera from the menu; on many phones the front one is limited to 30 fps.

The first time, macOS asks you to allow the OBS virtual camera in System Settings. It starts by
itself after that. macOS also asks for camera access for the preview. OBS may show a window about
other permissions; BifrostCam needs none of them, so continue.

The phone shows the picture for ten seconds, then a dim black screen to keep it cool. Tap it to see
the picture again. If it is upside down, turn the phone the other way up.

### If something is wrong

- **The video app shows the OBS logo:** click **Start Virtual Camera** in OBS.
- **It says OBS was already open:** quit OBS and start the camera again, or choose **BifrostCam**
  under **Scene Collection** in OBS and click **Start Virtual Camera**.
- **It keeps waiting for the phone:** unlock the phone, check that USB debugging is on and try another
  cable. Some only charge.

## Update

```sh
git pull
mac/install.sh          # the Mac app
./bifrostcam install    # the phone app
```

## From the terminal

`./bifrostcam` does the same without the menu bar app, until you press Ctrl-C. Use one or the other,
not both at once.

| Option | Default | |
|---|---|---|
| `--camera back\|front` | `back` | |
| `--size WIDTHxHEIGHT` | `1920x1080` | If the phone can't do it, its screen lists the sizes it can |
| `--fps N` | `60` | The most to use. Lower keeps the phone cooler, but adds delay |
| `--bitrate MBPS` | `12` | |
| `--ev N` | `0` | Exposure compensation, such as `-1` or `0.5` |
| `--focus auto\|METRES` | `auto` | Lock focus at a distance, such as `0.6` |
| `--no-obs` | | Only forward the stream |

`--no-obs` serves H.264 in MPEG-TS at `tcp://127.0.0.1:4777`, one reader at a time:

```sh
ffplay -fflags nobuffer -f mpegts tcp://127.0.0.1:4777
```

## What it changes in OBS

BifrostCam adds its own profile and scene collection to OBS and doesn't change yours. It also
turns on OBS's WebSocket server, which it uses to start the virtual camera. Other computers on
your network can reach that server, but need the password OBS generates for it. You can turn it
off in OBS under **Tools > WebSocket Server Settings**; BifrostCam turns it on again the next
time it opens OBS.

## Develop

| | |
|---|---|
| `app/` | The Android app, in Kotlin: camera, H.264 encoder and MPEG-TS over a local socket |
| `bifrostcam` | The script that connects the phone and opens OBS |
| `vcam.py` | Sets up the video source in OBS, starts its virtual camera, and closes OBS at the end |
| `mac/` | The menu bar app, in SwiftUI, which runs a copy of the two files above, and the decoder |

OBS adds about half a second when it decodes the phone's video itself, so
`mac/Sources/Decoder` does that and serves the frames to OBS at `tcp://127.0.0.1:4778`.

**Phone app:** building it needs a JDK (17 or newer) and the Android SDK. Homebrew's `openjdk@17` and
Android Studio's SDK are found by themselves; for others, set `JAVA_HOME` and `ANDROID_HOME`.

```sh
./bifrostcam install --build    # build it and install it on the phone
./gradlew testDebugUnitTest     # run the tests (needs ANDROID_HOME)
```

Your builds are signed with your own key, so switching between them and a released version removes
the app and installs it again. The script does that for you.

**Mac app:** `mac/build.sh` builds `mac/build/BifrostCam.app`, and `mac/install.sh` also installs it.
Run one of them again after changing `bifrostcam` or `vcam.py`. It is only signed for the Mac that
built it.

**Releases:** raise `versionCode` and `versionName` in `app/build.gradle.kts` and push to `main`. GitHub
then tests, signs and publishes the phone app. The Mac app has no releases.

## Licence

[MIT](LICENSE)
