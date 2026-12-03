// © 2026 Euntae Studio. All rights reserved.
import UIKit
import Capacitor
import WidgetKit

class MainViewController: CAPBridgeViewController {
    override func capacitorDidLoad() { bridge?.registerPluginInstance(WidgetBridgePlugin()) }
}

/// Hands the numbers the widget shows to the shared App Group.
@objc(WidgetBridgePlugin)
class WidgetBridgePlugin: CAPPlugin, CAPBridgedPlugin {
    let identifier = "WidgetBridgePlugin"
    let jsName = "WidgetBridge"
    let pluginMethods: [CAPPluginMethod] = [CAPPluginMethod(name: "update", returnType: CAPPluginReturnPromise)]

    @objc func update(_ call: CAPPluginCall) {
        guard let json = call.getString("json"),
              let store = UserDefaults(suiteName: "group.com.euntaestudio.weighly") else { return call.reject("no data") }
        store.set(json, forKey: "widget")
        WidgetCenter.shared.reloadAllTimelines()
        call.resolve()
    }
}
