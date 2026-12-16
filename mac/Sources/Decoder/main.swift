// Sits between the phone and OBS: decodes the phone's H.264 and serves plain frames.
//
// OBS decodes network video with a thread per core and each one holds back a frame, which adds
// about half a second on a recent Mac. Frames that are already decoded skip all of that.
//
// Usage: bifrostcam-decoder PHONE_PORT OBS_PORT

import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
signal(SIGPIPE, SIG_IGN)

let ports = CommandLine.arguments.dropFirst().compactMap { UInt16($0) }
guard ports.count == 2 else {
    print("usage: bifrostcam-decoder PHONE_PORT OBS_PORT")
    exit(2)
}
guard let listener = Socket(listeningOn: ports[1]) else {
    print("bifrostcam: port \(ports[1]) is taken. Is BifrostCam already running?")
    exit(1)
}

while let obs = listener.accept() {
    // The phone's camera runs while we're connected to it, so only connect when OBS is.
    guard let phone = Socket(connectingTo: ports[0]) else {
        obs.close()
        continue
    }
    let frames = FrameWriter(to: obs) { phone.shutdown() }
    let decoder = Decoder { frames.offer($0) }
    var demuxer = Demuxer()
    while let data = phone.read() {
        demuxer.feed(data) { decoder.decode($0) }
    }
    frames.finish()
    phone.close()
    obs.close()
}
