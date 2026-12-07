import Flutter
import Foundation

private let platformEnvironmentChannelName = "com.zainoai.app/platform_environment"

/// Answers questions about the process the app runs in.
final class PlatformEnvironmentBridge: ZainoBridge {
  static let shared = PlatformEnvironmentBridge()

  private var channel: FlutterMethodChannel?

  private init() {}

  func attach(to host: ZainoBridgeHost) {
    let channel = FlutterMethodChannel(
      name: platformEnvironmentChannelName,
      binaryMessenger: host.messenger
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "isIOSAppOnMac" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(ProcessInfo.processInfo.isiOSAppOnMac)
    }
    self.channel = channel
  }
}
