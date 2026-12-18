// © 2026 euntae studio. All rights reserved.
import UIKit
import Capacitor
import WidgetKit
import LocalAuthentication
import MessageUI
import UserNotifications
import StoreKit
import SafariServices

let appGroup = "group.com.euntaestudio.weighly"

class MainViewController: CAPBridgeViewController {
    override func capacitorDidLoad() {
        bridge?.registerPluginInstance(WidgetBridgePlugin())
        bridge?.registerPluginInstance(NativePlugin())
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        // Same colours as the launch screen (stone #F1F2F4 / graphite #0F1012), so there is no white flash before the page paints.
        let bg = UIColor { $0.userInterfaceStyle == .dark
            ? UIColor(red: 15/255, green: 16/255, blue: 18/255, alpha: 1)
            : UIColor(red: 241/255, green: 242/255, blue: 244/255, alpha: 1) }
        view.backgroundColor = bg
        webView?.isOpaque = false
        webView?.backgroundColor = bg
        webView?.scrollView.backgroundColor = bg
    }
}

/// Hands the numbers the widget shows to the shared App Group, and passes the widget's eye button back to the app.
@objc(WidgetBridgePlugin)
class WidgetBridgePlugin: CAPPlugin, CAPBridgedPlugin {
    let identifier = "WidgetBridgePlugin"
    let jsName = "WidgetBridge"
    let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "update", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getHide", returnType: CAPPluginReturnPromise),
    ]

    @objc func update(_ call: CAPPluginCall) {
        guard let json = call.getString("json"), let store = UserDefaults(suiteName: appGroup) else { return call.reject("no data") }
        store.set(json, forKey: "widget")
        // The widget's eye button wins until the app has read it (getHide).
        if !store.bool(forKey: "hidePending") { store.set(call.getBool("hide") ?? false, forKey: "hideNum") }
        WidgetCenter.shared.reloadAllTimelines()
        call.resolve()
    }

    @objc func getHide(_ call: CAPPluginCall) {
        guard let store = UserDefaults(suiteName: appGroup) else { return call.resolve(["pending": false]) }
        let pending = store.bool(forKey: "hidePending")
        store.set(false, forKey: "hidePending")
        call.resolve(["pending": pending, "hide": store.bool(forKey: "hideNum")])
    }
}

/// App-only features: a copy of the records in the app's own storage, share sheet, Face ID, reminders and the mail composer.
@objc(NativePlugin)
class NativePlugin: CAPPlugin, CAPBridgedPlugin, MFMailComposeViewControllerDelegate {
    let identifier = "NativePlugin"
    let jsName = "Native"
    let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "save", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "load", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "share", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "bioInfo", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "bioAuth", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "remind", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "mail", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "info", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "plusInfo", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "plusBuy", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "plusRestore", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "iconInfo", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "iconSet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "web", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "redeem", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "review", returnType: CAPPluginReturnPromise),
    ]
    static let plusID = "com.euntaestudio.weighly.plus"   // App Store Connect: non-consumable in-app purchase
    var updates: Task<Void, Never>?

    override func load() {
        // Finish purchases that complete outside the app (Ask to Buy, another device, refunds).
        updates = Task.detached {
            for await result in Transaction.updates { if case .verified(let tx) = result { await tx.finish() } }
        }
    }
    let storeKey = "weightlog.v1"   // same key as localStorage
    var mailCall: CAPPluginCall?

    // MARK: records copy (iOS can clear a web view's localStorage when space runs low; UserDefaults stays)
    @objc func save(_ call: CAPPluginCall) {
        guard let json = call.getString("json") else { return call.reject("no data") }
        UserDefaults.standard.set(json, forKey: storeKey)
        call.resolve()
    }
    @objc func load(_ call: CAPPluginCall) {
        if let s = UserDefaults.standard.string(forKey: storeKey) { call.resolve(["json": s]) } else { call.resolve([:]) }
    }

    // MARK: share sheet (backup .json, Excel .csv)
    @objc func share(_ call: CAPPluginCall) {
        guard let name = call.getString("name"), let text = call.getString("text") else { return call.reject("no data") }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do { try text.write(to: url, atomically: true, encoding: .utf8) } catch { return call.reject("write failed") }
        DispatchQueue.main.async {
            guard let vc = self.bridge?.viewController else { return call.reject("no view") }
            let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = vc.view
            sheet.popoverPresentationController?.sourceRect = CGRect(x: vc.view.bounds.midX, y: vc.view.bounds.maxY, width: 0, height: 0)
            sheet.completionWithItemsHandler = { _, done, _, _ in call.resolve(["completed": done]) }
            vc.present(sheet, animated: true)
        }
    }

    // MARK: Face ID / Touch ID
    @objc func bioInfo(_ call: CAPPluginCall) {
        let ctx = LAContext()
        var err: NSError?
        let ok = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
        let type = ctx.biometryType == .faceID ? "face" : ctx.biometryType == .touchID ? "touch" : "none"
        call.resolve(["available": ok, "type": type])
    }
    @objc func bioAuth(_ call: CAPPluginCall) {
        let ctx = LAContext()
        ctx.localizedFallbackTitle = ""   // the app's own passcode pad is the fallback
        ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: call.getString("reason") ?? "Weighly") { ok, _ in
            call.resolve(["ok": ok])
        }
    }

    // MARK: weigh-in reminder (local notifications on this phone)
    // One-off notifications for the dates the app sends (next ~60 days on the chosen weekdays).
    // The app leaves out today once today is logged, and sends a fresh list every time it saves or opens,
    // so no reminder arrives on a day that already has an entry. iOS keeps at most 64 pending.
    @objc func remind(_ call: CAPPluginCall) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard call.getBool("on") ?? false else { return call.resolve(["granted": true]) }
        let hour = call.getInt("hour") ?? 8, minute = call.getInt("minute") ?? 0
        let dates = Array((call.getArray("dates", String.self) ?? []).prefix(60))
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return call.resolve(["granted": false]) }
            for d in dates {
                let p = d.split(separator: "-").compactMap { Int($0) }
                guard p.count == 3 else { continue }
                let c = UNMutableNotificationContent()
                c.title = call.getString("title") ?? "Weighly"
                c.body = call.getString("body") ?? ""
                c.sound = .default
                var dc = DateComponents(); dc.year = p[0]; dc.month = p[1]; dc.day = p[2]; dc.hour = hour; dc.minute = minute
                center.add(UNNotificationRequest(identifier: "weighly.remind.\(d)", content: c,
                                                 trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: false)))
            }
            call.resolve(["granted": true])
        }
    }

    // MARK: phone model and iOS version, for the contact mail
    @objc func info(_ call: CAPPluginCall) {
        var sys = utsname(); uname(&sys)
        let id = withUnsafeBytes(of: &sys.machine) { raw in String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self) }
        call.resolve(["model": id, "os": UIDevice.current.systemVersion])
    }

    // MARK: Weighly Plus (StoreKit 2, one non-consumable product)
    static func owned() async -> Bool {
        for await result in Transaction.currentEntitlements {
            if case .verified(let tx) = result, tx.productID == plusID, tx.revocationDate == nil { return true }
        }
        return false
    }
    @objc func plusInfo(_ call: CAPPluginCall) {
        Task {
            let test = (Bundle.main.object(forInfoDictionaryKey: "WeighlyPlusTest") as? String)?.uppercased() == "YES"
            var out: [String: Any] = ["test": test, "owned": await NativePlugin.owned()]
            if let p = try? await Product.products(for: [NativePlugin.plusID]).first { out["price"] = p.displayPrice }
            call.resolve(out)
        }
    }
    @objc func plusBuy(_ call: CAPPluginCall) {
        Task {
            guard let p = try? await Product.products(for: [NativePlugin.plusID]).first else { return call.resolve(["error": "no product"]) }
            do {
                switch try await p.purchase() {
                case .success(let result):
                    if case .verified(let tx) = result { await tx.finish(); call.resolve(["owned": true]) }
                    else { call.resolve(["error": "unverified"]) }
                case .userCancelled: call.resolve(["cancelled": true])
                case .pending: call.resolve(["pending": true])
                @unknown default: call.resolve(["error": "unknown"])
                }
            } catch { call.resolve(["error": error.localizedDescription]) }
        }
    }
    // Apple's own rating prompt (the system decides whether it really shows)
    @objc func review(_ call: CAPPluginCall) {
        Task { @MainActor in
            guard let scene = self.bridge?.viewController?.view.window?.windowScene else { return call.reject("no scene") }
            if #available(iOS 16.0, *) { AppStore.requestReview(in: scene) } else { SKStoreReviewController.requestReview(in: scene) }
            call.resolve(["ok": true])
        }
    }
    // offer code sheet from the App Store (Weighly Plus codes)
    @objc func redeem(_ call: CAPPluginCall) {
        Task { @MainActor in
            guard let scene = self.bridge?.viewController?.view.window?.windowScene else { return call.reject("no scene") }
            if #available(iOS 16.0, *) {
                do { try await AppStore.presentOfferCodeRedeemSheet(in: scene); call.resolve(["ok": true]) }
                catch { call.reject(error.localizedDescription) }
            } else { SKPaymentQueue.default().presentCodeRedemptionSheet(); call.resolve(["ok": true]) }
        }
    }
    @objc func plusRestore(_ call: CAPPluginCall) {
        Task {
            try? await AppStore.sync()
            call.resolve(["owned": await NativePlugin.owned()])
        }
    }

    // MARK: app icon (alternate icons in the asset catalog; nil = main sage icon)
    @objc func iconInfo(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            var out: [String: Any] = ["supported": UIApplication.shared.supportsAlternateIcons]
            if let n = UIApplication.shared.alternateIconName { out["name"] = n }
            call.resolve(out)
        }
    }
    @objc func iconSet(_ call: CAPPluginCall) {
        let name = call.getString("name")   // missing/null = back to the main icon
        DispatchQueue.main.async {
            UIApplication.shared.setAlternateIconName(name) { err in call.resolve(["ok": err == nil]) }
        }
    }

    // MARK: in-app web view (Safari view) for the privacy policy page
    @objc func web(_ call: CAPPluginCall) {
        guard let s = call.getString("url"), let url = URL(string: s), url.scheme == "https" else { return call.reject("bad url") }
        DispatchQueue.main.async {
            guard let vc = self.bridge?.viewController else { return call.reject("no view") }
            let sv = SFSafariViewController(url: url)
            sv.dismissButtonStyle = .close
            vc.present(sv, animated: true)
            call.resolve(["ok": true])
        }
    }

    // MARK: mail composer inside the app (falls back to mailto: when Mail has no account)
    @objc func mail(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            guard MFMailComposeViewController.canSendMail(), let vc = self.bridge?.viewController else { return call.resolve(["ok": false]) }
            let m = MFMailComposeViewController()
            m.mailComposeDelegate = self
            m.setToRecipients([call.getString("to") ?? "euntaestudio@gmail.com"])
            m.setSubject(call.getString("subject") ?? "")
            m.setMessageBody(call.getString("body") ?? "", isHTML: false)
            self.mailCall = call
            vc.present(m, animated: true)
        }
    }
    func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
        controller.dismiss(animated: true)
        mailCall?.resolve(["ok": true, "sent": result == .sent])
        mailCall = nil
    }
}
