import AVFoundation
import Flutter
import UIKit
import native_geofence

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var alertPlayer: AVAudioPlayer?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Used by plugin: native_geofence
    // Geofence events can launch the app in the background without a UI scene
    NativeGeofencePlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    // Used by plugin: flutter_local_notifications
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // Flutter has no alert sound on iOS, so finished recipe timers ring here
    let timerChannel = FlutterMethodChannel(
      name: "com.tombursch.kitchenowl/timer",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    timerChannel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "startAlert":
        self?.startAlert()
        result(nil)
      case "stopAlert":
        self?.stopAlert()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func startAlert() {
    guard alertPlayer == nil else { return }
    do {
      // Like an alarm, it should be heard when the ring switch is off
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, options: [.duckOthers])
      try session.setActive(true)
      let player = try AVAudioPlayer(data: AppDelegate.alertSound())
      player.numberOfLoops = -1
      player.play()
      alertPlayer = player
    } catch {
      // A sound that cannot be played is not worth failing for
    }
  }

  private func stopAlert() {
    guard let player = alertPlayer else { return }
    player.stop()
    alertPlayer = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  /// Two seconds of audio as a WAV file: three short beeps and a pause
  private static func alertSound() -> Data {
    let sampleRate = 44100
    let sampleCount = sampleRate * 2
    var samples = [Int16](repeating: 0, count: sampleCount)
    let beepLength = Int(0.18 * Double(sampleRate))
    for beep in 0..<3 {
      let start = Int(Double(beep) * 0.3 * Double(sampleRate))
      for i in 0..<beepLength {
        // Fading in and out avoids clicks
        let fade = min(1.0, Double(min(i, beepLength - i)) / 400.0)
        let wave = sin(2.0 * Double.pi * 880.0 * Double(i) / Double(sampleRate))
        samples[start + i] = Int16(wave * fade * 0.8 * Double(Int16.max))
      }
    }

    var data = Data()
    func append<T: FixedWidthInteger>(_ value: T) {
      withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
    let dataSize = UInt32(sampleCount * 2)
    data.append(contentsOf: Array("RIFF".utf8))
    append(36 + dataSize)
    data.append(contentsOf: Array("WAVEfmt ".utf8))
    append(UInt32(16))  // size of the format chunk
    append(UInt16(1))  // PCM
    append(UInt16(1))  // mono
    append(UInt32(sampleRate))
    append(UInt32(sampleRate * 2))  // bytes per second
    append(UInt16(2))  // bytes per sample
    append(UInt16(16))  // bits per sample
    data.append(contentsOf: Array("data".utf8))
    append(dataSize)
    samples.forEach { append($0) }
    return data
  }
}
