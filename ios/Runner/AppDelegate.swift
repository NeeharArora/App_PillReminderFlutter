import Flutter
import UIKit
import UserNotifications
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// The engine behind the window, while there is one.
  private weak var windowEngine: AnyObject?
  /// Stands in for it when a notification button starts the app without a window.
  private var headlessEngine: FlutterEngine?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    // Gives the engine that handles notification buttons its plugins.
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    headlessEngine?.destroyContext()
    headlessEngine = nil
    windowEngine = engineBridge.pluginRegistry as AnyObject
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    // Without an engine there is no plugin to pass the answer to, and it would
    // be lost.
    if windowEngine == nil && headlessEngine == nil {
      let engine = FlutterEngine(name: "headless", project: nil, allowHeadlessExecution: true)
      engine.run()
      GeneratedPluginRegistrant.register(with: engine)
      headlessEngine = engine
    }
    // The plugin reports completion before the Dart code has run. Ask iOS for
    // time, or it may suspend the app before the answer is saved.
    let app = UIApplication.shared
    var task = UIBackgroundTaskIdentifier.invalid
    task = app.beginBackgroundTask { app.endBackgroundTask(task) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 20) { app.endBackgroundTask(task) }
    super.userNotificationCenter(
      center, didReceive: response, withCompletionHandler: completionHandler)
  }
}
