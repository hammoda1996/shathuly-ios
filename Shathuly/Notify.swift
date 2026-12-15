import AVFoundation
import SwiftUI
import UIKit
import UserNotifications
#if canImport(FirebaseCore)
import FirebaseCore
import FirebaseMessaging
#endif

// MARK: - مدخلُ التطبيق: الإشعاراتُ وفتحُ ما يُلمس منها

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// يُفتح مسارُ الإشعار في التطبيق — يضعه `ShathulyApp`.
    static var open: ((String) -> Void)?
    /// إشعارٌ لُمس قبل أن تجهز الواجهة.
    static var pending: String?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Push.start()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Push.apns(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}

    /// والتطبيقُ مفتوحٌ يظهر الإشعارُ أيضاً — إلّا رسالةً من المحادثة المفتوحة.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        var url = (info["url"] as? String) ?? ""
        if url.hasPrefix(Site.origin) { url = String(url.dropFirst(Site.origin.count)) }
        if url.hasPrefix("/") {
            if let open = AppDelegate.open {
                DispatchQueue.main.async { open(url) }
            } else {
                AppDelegate.pending = url
            }
        }
        completionHandler()
    }
}

// MARK: - إشعاراتُ الخادم (Firebase) — الرسائلُ والتذكيرُ والطلبات

enum Push {
    /// يعمل إذا وُضع ملفُّ إعداد Firebase في التطبيق — وإلّا بقي التطبيقُ بلا إشعارات خادمٍ ولم يُخفق شيء.
    private(set) static var ready = false
    private static var lastToken = UserDefaults.standard.string(forKey: "push.token") ?? ""

    static func start() {
        #if canImport(FirebaseCore)
        guard Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else { return }
        FirebaseApp.configure()
        Messaging.messaging().delegate = Listener.shared
        ready = true
        #endif
    }

    static func apns(_ token: Data) {
        #if canImport(FirebaseCore)
        if ready { Messaging.messaging().apnsToken = token }
        #endif
    }

    /// يُسأل الإذنُ مرّةً (والنظامُ لا يسأل ثانيةً)، ثمّ يُسجَّل الجهاز.
    @MainActor
    static func register() async {
        if Demo.on { return }
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted, ready else { return }
        UIApplication.shared.registerForRemoteNotifications()
        #if canImport(FirebaseCore)
        if let token = try? await Messaging.messaging().token() {
            await upload(token)
        }
        #endif
    }

    static func upload(_ token: String) async {
        let cookie = await Api.cookie()
        guard cookie != nil else { return }
        do {
            _ = try await Api.call("POST", "/api/app/v1/device-token", body: ["token": token, "platform": "ios"], cookie: cookie)
            lastToken = token
            UserDefaults.standard.set(token, forKey: "push.token")
        } catch {}
    }

    /// عند الخروج — لا يصل إشعارُ صاحب الحساب إلى جهازٍ خرج منه.
    static func forget() async {
        let token = lastToken
        guard !token.isEmpty else { return }
        let cookie = await Api.cookie()
        let q = token.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? token
        _ = try? await Api.call("DELETE", "/api/app/v1/device-token?token=\(q)", cookie: cookie)
    }

    #if canImport(FirebaseCore)
    private final class Listener: NSObject, MessagingDelegate {
        static let shared = Listener()
        func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
            guard let fcmToken, !fcmToken.isEmpty else { return }
            Task { await Push.upload(fcmToken) }
        }
    }
    #endif
}

// MARK: - تنبيهُ الصلاة — في الجهاز لا في الخادم (كـ`Adhan.kt`)

/// يعمل بلا شبكة، ويقع في وقته: مواقيتُ أيّامٍ محفوظةٌ تُجدَّل إشعاراتٍ في النظام.
/// والأذانُ صوتُ الإشعار — وآبل لا تقبل صوتاً أطولَ من ثلاثين ثانية، فيُقصّ
/// أذانُ المكتبة إلى أوّله ويُحفظ في الجهاز مرّةً واحدة.
enum Prayers {
    private static let prefix = "prayer-"
    private static let letters = Array("fdami")
    private static let names = ["الفجر", "الظهر", "العصر", "المغرب", "العشاء"]

    struct Plan {
        var days: [PrayerDay]
        var notify: String
        var sound: String
        var before: Int
        var soundFile: (id: String, url: String)?
        var fajrFile: (id: String, url: String)?
    }

    /// يُعاد الجدولُ كلُّه من آخر ما في الجهاز — والإعادةُ لا تضرّ.
    @MainActor
    static func reschedule(_ snap: Snapshot?) async {
        if Demo.on { return }
        var plan: Plan?
        if let s = snap {
            plan = Plan(days: s.prayers, notify: s.prayerNotify, sound: s.prayerSound, before: s.prayerBefore)
        }
        /* مواقيتُ عشرة أيّامٍ وملفُّ الأذان من صفحة الصلاة */
        let cookie = await Api.cookie()
        if cookie != nil, let o = try? await Api.call("GET", "/api/app/v1/prayer", cookie: cookie) {
            let st = o.obj("settings") ?? [:]
            let days = o.arr("days").map { p in
                PrayerDay(
                    date: p.str("date"),
                    fajr: Clock.parse(p.str("fajr")), sunrise: Clock.parse(p.str("sunrise")),
                    dhuhr: Clock.parse(p.str("dhuhr")), asr: Clock.parse(p.str("asr")),
                    maghrib: Clock.parse(p.str("maghrib")), isha: Clock.parse(p.str("isha")),
                    estimated: p.bool("estimated")
                )
            }
            func file(_ k: String) -> (id: String, url: String)? {
                guard let f = o.obj(k), !f.str("id").isEmpty, !f.str("url").isEmpty else { return nil }
                return (f.str("id"), f.str("url"))
            }
            plan = Plan(
                days: days.isEmpty ? (plan?.days ?? []) : days,
                notify: st.str("notify"),
                sound: st.str("sound").isEmpty ? "adhan" : st.str("sound"),
                before: max(0, min(60, st.int("before"))),
                soundFile: file("sound_file"),
                fajrFile: file("fajr_file")
            )
            if let data = try? JSONSerialization.data(withJSONObject: o) {
                UserDefaults.standard.set(data, forKey: "prayer.doc")
            }
        }
        guard let plan else { return }
        await schedule(plan)
    }

    static func clear() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
    }

    private static func schedule(_ plan: Plan) async {
        await clear()
        guard !plan.notify.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }

        /* صوتُ الأذان: يُجهَّز إن لم يكن، ويُستعمل ما جهز */
        var adhan: String?
        var fajrAdhan: String?
        if plan.sound == "adhan" || plan.sound == "adhan_fajr" {
            if let f = plan.soundFile { adhan = await AdhanSound.prepare(id: f.id, url: f.url) }
            if plan.sound == "adhan_fajr", let f = plan.fajrFile { fajrAdhan = await AdhanSound.prepare(id: f.id, url: f.url) }
        }

        let now = Clock.now()
        let before = TimeInterval(plan.before * 60)
        var n = 0
        outer: for day in plan.days {
            for (i, item) in day.five.enumerated() {
                if n >= 50 { break outer }
                guard plan.notify.contains(letters[i]), let at = item.1 else { continue }
                /* بساعة الجهاز — والمواقيتُ بساعة الخادم */
                let fire = at.addingTimeInterval(-before - Clock.skew)
                if fire <= Date().addingTimeInterval(5) || at <= now { continue }

                let name = names[i]
                let content = UNMutableNotificationContent()
                content.title = name
                content.body = plan.before > 0 ? "بقي \(plan.before) دقيقة على أذان \(name)" : "حان الآن وقتُ صلاة \(name)"
                content.threadIdentifier = "prayer"
                switch plan.sound {
                case "silent":
                    content.sound = nil
                case "beep":
                    content.sound = .default
                default:
                    let file = (i == 0 ? fajrAdhan : nil) ?? adhan
                    content.sound = file.map { UNNotificationSound(named: UNNotificationSoundName($0)) } ?? .default
                }
                if #available(iOS 15.0, *) { content.interruptionLevel = .active }

                let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                let req = UNNotificationRequest(identifier: "\(prefix)\(day.date)-\(i)", content: content, trigger: trigger)
                try? await center.add(req)
                n += 1
            }
        }
    }
}

/// أذانُ المكتبة صوتاً للإشعار: يُنزَّل بالجلسة، ويُقصّ إلى تسعٍ وعشرين ثانيةً ونصف
/// بخفوتٍ في آخره، ويُكتب PCM في `Library/Sounds` (فهي التي يقرأ منها النظام).
enum AdhanSound {
    private static var dir: URL {
        let lib = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
        let d = lib.appendingPathComponent("Sounds", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func prepare(id: String, url: String) async -> String? {
        let safe = id.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        guard !safe.isEmpty else { return nil }
        let name = "adhan-\(safe).caf"
        let dest = dir.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: dest.path) { return name }

        let full = url.hasPrefix("http") ? url : Site.origin + (url.hasPrefix("/") ? url : "/" + url)
        guard let src = URL(string: full) else { return nil }
        var req = URLRequest(url: src)
        if let cookie = await Api.cookie() { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        guard let got = try? await URLSession.shared.data(for: req),
              (got.1 as? HTTPURLResponse)?.statusCode == 200, got.0.count < 25 * 1024 * 1024
        else { return nil }
        let data = got.0
        let ext = src.pathExtension.isEmpty ? "mp3" : src.pathExtension
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("adhan-src-\(safe).\(ext)")
        do { try data.write(to: tmp) } catch { return nil }
        defer { try? FileManager.default.removeItem(at: tmp) }

        let ok = await Task.detached(priority: .utility) { convert(tmp, to: dest) }.value
        return ok ? name : nil
    }

    private static func convert(_ src: URL, to dest: URL) -> Bool {
        do {
            let input = try AVAudioFile(forReading: src)
            let format = input.processingFormat
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: format.channelCount,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
            ]
            let tmpOut = dest.deletingLastPathComponent().appendingPathComponent(".part-" + dest.lastPathComponent)
            try? FileManager.default.removeItem(at: tmpOut)
            let output = try AVAudioFile(forWriting: tmpOut, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            let limit = AVAudioFramePosition(format.sampleRate * 29.5)
            let fade = AVAudioFramePosition(format.sampleRate * 2)
            var written: AVAudioFramePosition = 0
            while written < limit {
                let want = AVAudioFrameCount(min(8192, limit - written))
                guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: want) else { break }
                try input.read(into: buf, frameCount: want)
                if buf.frameLength == 0 { break }
                /* خفوتٌ في الثانيتين الأخيرتين — فلا ينقطع الأذانُ بغتة */
                if let ch = buf.floatChannelData, written + AVAudioFramePosition(buf.frameLength) > limit - fade {
                    for f in 0..<Int(buf.frameLength) {
                        let pos = written + AVAudioFramePosition(f)
                        let left = limit - pos
                        if left < fade {
                            let g = Float(max(0, left)) / Float(fade)
                            for c in 0..<Int(format.channelCount) { ch[c][f] *= g }
                        }
                    }
                }
                try output.write(from: buf)
                written += AVAudioFramePosition(buf.frameLength)
            }
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmpOut, to: dest)
            return written > 0
        } catch {
            return false
        }
    }
}
