import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
import IOKit
import IOKit.ps

// MARK: - Localization (EN / ES auto-detected from macOS locale)

enum L10n {
    static let isSpanish: Bool = {
        let langs = Locale.preferredLanguages
        guard let first = langs.first?.lowercased() else { return false }
        return first.hasPrefix("es")
    }()

    static var activityTitle: String { isSpanish ? "Batería" : "Battery" }
    static var charging: String { isSpanish ? "Cargando" : "Charging" }
    static var fullyCharged: String { isSpanish ? "Carga completa" : "Fully Charged" }
    static var pluggedIn: String { isSpanish ? "Conectado a corriente" : "Plugged In" }
    static var batteryCharging: String { isSpanish ? "Cargando batería" : "Charging Battery" }
    static var remaining: String { isSpanish ? "restantes" : "left" }
    static var calculating: String { isSpanish ? "Calculando tiempo restante..." : "Calculating time remaining..." }
}

// MARK: - Models

struct BatteryState: Equatable {
    let isACPower: Bool
    let isCharging: Bool
    let isCharged: Bool
    let percent: Int
    let timeToFullMinutes: Int?
    let watts: Int?

    /// Visible only while actively charging and below 100%.
    var shouldShow: Bool {
        return isCharging && !isCharged && percent < 100
    }

    /// 0-10%: red, 11-60%: yellow, 61-99%: green
    var tintColor: String {
        if percent <= 10 {
            return "red"
        } else if percent <= 60 {
            return "yellow"
        } else {
            return "green"
        }
    }

    var progressValue: Double {
        return Double(max(0, min(100, percent))) / 100.0
    }

    var formattedTimeRemaining: String? {
        guard let mins = timeToFullMinutes, mins > 0, mins < 60 * 24 else {
            return nil
        }
        let hours = mins / 60
        let rem = mins % 60
        if hours > 0 && rem > 0 {
            return "\(hours)h \(rem)m"
        } else if hours > 0 {
            return "\(hours)h"
        } else {
            return "\(rem)m"
        }
    }

    var sneakPeekCenterText: String {
        if isCharged || percent >= 100 {
            return L10n.fullyCharged
        }
        if !isCharging && isACPower {
            return L10n.pluggedIn
        }
        if let timeStr = formattedTimeRemaining {
            return "\(L10n.charging) · \(timeStr)"
        }
        if let w = watts, w > 0 {
            return "\(L10n.charging) · \(w) W"
        }
        return L10n.charging
    }

    var lakeSubtitleText: String {
        var parts: [String] = []
        if let timeStr = formattedTimeRemaining {
            parts.append("\(timeStr) \(L10n.remaining)")
        }
        if let w = watts, w > 0 {
            parts.append("\(w) W")
        }
        if parts.isEmpty {
            return L10n.calculating
        }
        return parts.joined(separator: " · ")
    }
}

struct PluginSettings: Equatable {
    var compactStyle: String = "Ring with Percentage"
    var showSneakPeekOnConnect: Bool = true
    var showBriefAlertAt100: Bool = true
    var priority: String = "Normal"

    var apiPriority: String {
        let lower = priority.lowercased()
        return (lower == "low" || lower == "baja") ? "low" : "normal"
    }

    var usePercentageInCompact: Bool {
        let lower = compactStyle.lowercased()
        return lower == "percentage" || lower == "porcentaje"
    }

    var useRingWithPercentInCompact: Bool {
        let lower = compactStyle.lowercased()
        return lower == "ring with percentage" || lower == "anillo con porcentaje"
    }
}

// MARK: - Ring + Percentage Badge Renderer (Headless CoreGraphics/CoreText)

enum RingBadgeRenderer {
    private static var cacheKey: String?
    private static var cacheBase64: String?

    private static func rgb(for tint: String) -> (CGFloat, CGFloat, CGFloat) {
        switch tint {
        case "red":
            return (1.0, 0.27, 0.23)      // #FF453A
        case "yellow":
            return (1.0, 0.84, 0.04)      // #FFD60A
        default:
            return (0.19, 0.82, 0.35)     // #30D158
        }
    }

    static func renderPNGData(percent: Int, tint: String) -> Data? {
        let clamped = max(0, min(100, percent))
        let size = 96
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)
        ctx.setShouldSmoothFonts(true)

        let center = CGPoint(x: 48.0, y: 48.0)
        let radius: CGFloat = 40.0
        let lineWidth: CGFloat = 10.0
        let (r, g, b) = rgb(for: tint)

        // Subtle tinted background track ring
        ctx.setLineWidth(lineWidth)
        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [r, g, b, 0.24])!)
        ctx.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2.0, clockwise: false)
        ctx.strokePath()

        // Progress arc clockwise from 12 o'clock
        if clamped > 0 {
            let fraction = CGFloat(clamped) / 100.0
            let startAngle: CGFloat = .pi / 2.0
            let endAngle: CGFloat = startAngle - fraction * (.pi * 2.0)

            ctx.setLineCap(.round)
            ctx.setLineWidth(lineWidth)
            ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [r, g, b, 1.0])!)
            ctx.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: true)
            ctx.strokePath()
        }

        // Bold rounded percentage digits centered inside the ring
        let text = "\(clamped)"
        let fontSize: CGFloat = clamped < 10 ? 42.0 : (clamped < 100 ? 37.0 : 30.0)
        let baseFont = CTFontCreateUIFontForLanguage(.system, fontSize, nil)
            ?? CTFontCreateWithName("HelveticaNeue-Bold" as CFString, fontSize, nil)

        var font = baseFont
        let boldTraits: [CFString: Any] = [
            kCTFontWeightTrait: 0.45 // bold
        ]
        let attrs: [CFString: Any] = [
            kCTFontTraitsAttribute: boldTraits
        ]
        let desc = CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(baseFont), attrs as CFDictionary)
        font = CTFontCreateCopyWithAttributes(baseFont, fontSize, nil, desc)

        let white = CGColor(colorSpace: colorSpace, components: [1.0, 1.0, 1.0, 1.0])!
        let attrStr = NSAttributedString(
            string: text,
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): white
            ]
        )
        let line = CTLineCreateWithAttributedString(attrStr)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)

        let textX = center.x - bounds.width / 2.0 - bounds.origin.x
        let textY = center.y - bounds.height / 2.0 - bounds.origin.y
        ctx.textPosition = CGPoint(x: textX, y: textY)
        CTLineDraw(line, ctx)

        guard let cgImage = ctx.makeImage() else { return nil }
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutableData as Data
    }

    static func base64PNG(percent: Int, tint: String) -> String? {
        let key = "\(percent)|\(tint)"
        if cacheKey == key, let cached = cacheBase64 {
            return cached
        }
        guard let data = renderPNGData(percent: percent, tint: tint) else { return nil }
        let encoded = data.base64EncodedString()
        cacheKey = key
        cacheBase64 = encoded
        return encoded
    }
}

// MARK: - Settings Reader

final class SettingsStore {
    private let settingsPath: String?
    private var lastMtime: Date?
    private(set) var current: PluginSettings

    init() {
        self.settingsPath = ProcessInfo.processInfo.environment["DYNAMICLAKE_PLUGIN_SETTINGS_PATH"]
        self.current = SettingsStore.readFromEnv()
        _ = reloadIfChanged()
    }

    private static func readFromEnv() -> PluginSettings {
        let env = ProcessInfo.processInfo.environment
        var settings = PluginSettings()
        if let style = env["DYNAMICLAKE_SETTING_COMPACT_STYLE"], !style.isEmpty {
            settings.compactStyle = style
        }
        if let show = env["DYNAMICLAKE_SETTING_SHOW_SNEAK_PEEK_ON_CONNECT"] {
            settings.showSneakPeekOnConnect = (show == "1" || show.lowercased() == "true")
        }
        if let alert100 = env["DYNAMICLAKE_SETTING_SHOW_BRIEF_ALERT_AT_100"] {
            settings.showBriefAlertAt100 = (alert100 == "1" || alert100.lowercased() == "true")
        }
        if let prio = env["DYNAMICLAKE_SETTING_PRIORITY"], !prio.isEmpty {
            settings.priority = prio
        }
        return settings
    }

    @discardableResult
    func reloadIfChanged() -> Bool {
        guard let path = settingsPath, !path.isEmpty else { return false }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let mtime = attrs[.modificationDate] as? Date else {
            return false
        }
        if let last = lastMtime, last == mtime {
            return false
        }
        lastMtime = mtime

        guard let data = FileManager.default.contents(atPath: path),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let values = root["values"] as? [String: Any] else {
            return false
        }

        var updated = current
        if let style = values["compactStyle"] as? String {
            updated.compactStyle = style
        }
        if let show = values["showSneakPeekOnConnect"] as? Bool {
            updated.showSneakPeekOnConnect = show
        }
        if let alert100 = values["showBriefAlertAt100"] as? Bool {
            updated.showBriefAlertAt100 = alert100
        }
        if let prio = values["priority"] as? String {
            updated.priority = prio
        }

        if updated != current {
            current = updated
            return true
        }
        return false
    }
}

// MARK: - Battery Reader (IOKit)

enum BatteryReader {
    static func read() -> BatteryState {
        var isACPower = false
        var isCharging = false
        var isCharged = false
        var percent = 0
        var timeToFull: Int? = nil

        if let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] {
            for source in list {
                guard let desc = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else {
                    continue
                }
                let type = desc[kIOPSTypeKey] as? String
                if type != nil && type != kIOPSInternalBatteryType {
                    continue
                }

                if let powerState = desc[kIOPSPowerSourceStateKey] as? String {
                    isACPower = (powerState == kIOPSACPowerValue)
                }
                if let charging = desc[kIOPSIsChargingKey] as? Bool {
                    isCharging = charging
                }
                if let charged = desc[kIOPSIsChargedKey] as? Bool {
                    isCharged = charged
                }

                let cur = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
                let maxCap = desc[kIOPSMaxCapacityKey] as? Int ?? 100
                if maxCap > 0 {
                    percent = min(100, max(0, Int((Double(cur) / Double(maxCap) * 100.0).rounded())))
                } else {
                    percent = min(100, max(0, cur))
                }

                if let ttf = desc[kIOPSTimeToFullChargeKey] as? Int, ttf > 0, ttf < 65535 {
                    timeToFull = ttf
                }
                break
            }
        }

        let smartInfo = readSmartBatteryDetails()
        if timeToFull == nil, let avgFull = smartInfo.avgTimeToFull, avgFull > 0, avgFull < 65535 {
            timeToFull = avgFull
        }

        return BatteryState(
            isACPower: isACPower,
            isCharging: isCharging,
            isCharged: isCharged,
            percent: percent,
            timeToFullMinutes: timeToFull,
            watts: smartInfo.watts
        )
    }

    private static func readSmartBatteryDetails() -> (watts: Int?, avgTimeToFull: Int?) {
        let matching = IOServiceMatching("AppleSmartBattery")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return (nil, nil) }
        defer { IOObjectRelease(service) }

        var propsRef: Unmanaged<CFMutableDictionary>?
        let kr = IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0)
        guard kr == KERN_SUCCESS, let props = propsRef?.takeRetainedValue() as? [String: Any] else {
            return (nil, nil)
        }

        var watts: Int? = nil
        if let voltageMV = props["Voltage"] as? Int64,
           let amperageMA = props["InstantAmperage"] as? Int64,
           voltageMV > 0, amperageMA > 0 {
            let computed = Double(voltageMV) * Double(amperageMA) / 1_000_000.0
            if computed >= 1.0 && computed <= 300.0 {
                watts = Int(computed.rounded())
            }
        }

        let avgFull = props["AvgTimeToFull"] as? Int
        return (watts, avgFull)
    }
}

// MARK: - DynamicLake Framed Socket Client

final class DynamicLakeSocketClient {
    private let socketPath: String
    private var fd: Int32 = -1
    private let writeLock = NSLock()
    private let readQueue = DispatchQueue(label: "com.dynamiclake.battery-charge.reader")
    private var isReading = false

    var onMessage: (([String: Any]) -> Void)?
    var onDisconnect: (() -> Void)?

    init(socketPath: String) {
        self.socketPath = socketPath
    }

    deinit {
        closeSocket()
    }

    var isConnected: Bool {
        writeLock.lock()
        defer { writeLock.unlock() }
        return fd >= 0
    }

    func connect() -> Bool {
        writeLock.lock()
        defer { writeLock.unlock() }

        if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }

        let newFD = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard newFD >= 0 else { return false }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)

        let pathBytes = socketPath.utf8CString
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count <= maxLen else {
            Darwin.close(newFD)
            return false
        }

        withUnsafeMutableBytes(of: &addr.sun_path) { rawBuf in
            for i in 0..<pathBytes.count {
                rawBuf[i] = UInt8(bitPattern: pathBytes[i])
            }
        }

        let addrLen = socklen_t(MemoryLayout<sa_family_t>.size + pathBytes.count)
        let res = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(newFD, sockPtr, addrLen)
            }
        }

        if res != 0 {
            Darwin.close(newFD)
            return false
        }

        fd = newFD
        startReadLoop(for: newFD)
        return true
    }

    func closeSocket() {
        writeLock.lock()
        let oldFD = fd
        fd = -1
        writeLock.unlock()

        if oldFD >= 0 {
            Darwin.shutdown(oldFD, SHUT_RDWR)
            Darwin.close(oldFD)
        }
    }

    @discardableResult
    func send(_ payload: [String: Any]) -> Bool {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
            return false
        }

        var lengthBE = UInt32(data.count).bigEndian
        var frame = Data(bytes: &lengthBE, count: 4)
        frame.append(data)

        writeLock.lock()
        let currentFD = fd
        writeLock.unlock()

        guard currentFD >= 0 else { return false }

        return frame.withUnsafeBytes { rawBuf -> Bool in
            guard let base = rawBuf.baseAddress else { return false }
            var totalSent = 0
            while totalSent < frame.count {
                let sent = Darwin.send(currentFD, base.advanced(by: totalSent), frame.count - totalSent, 0)
                if sent <= 0 {
                    if errno == EINTR { continue }
                    closeSocket()
                    return false
                }
                totalSent += sent
            }
            return true
        }
    }

    private func startReadLoop(for readFD: Int32) {
        readQueue.async { [weak self] in
            var header = [UInt8](repeating: 0, count: 4)
            while true {
                guard self?.readExact(fd: readFD, into: &header, count: 4) == true else {
                    break
                }
                let length = Int(UInt32(header[0]) << 24 | UInt32(header[1]) << 16 | UInt32(header[2]) << 8 | UInt32(header[3]))
                if length <= 0 || length > 512 * 1024 {
                    break
                }
                var body = [UInt8](repeating: 0, count: length)
                guard self?.readExact(fd: readFD, into: &body, count: length) == true else {
                    break
                }
                let data = Data(body)
                if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    self?.onMessage?(obj)
                }
            }

            if let self = self {
                self.writeLock.lock()
                let stillSame = (self.fd == readFD)
                if stillSame {
                    Darwin.close(readFD)
                    self.fd = -1
                }
                self.writeLock.unlock()
                if stillSame {
                    self.onDisconnect?()
                }
            }
        }
    }

    private func readExact(fd: Int32, into buffer: inout [UInt8], count: Int) -> Bool {
        var offset = 0
        while offset < count {
            let n = buffer.withUnsafeMutableBytes { rawBuf -> Int in
                guard let base = rawBuf.baseAddress else { return -1 }
                return Darwin.recv(fd, base.advanced(by: offset), count - offset, 0)
            }
            if n < 0 {
                if errno == EINTR { continue }
                return false
            }
            if n == 0 {
                return false
            }
            offset += n
        }
        return true
    }
}

// MARK: - Payload Builder

struct ProtocolCapabilities {
    let supportsNumericText: Bool
    let supportsPresentSneakPeek: Bool
    let supportsLake: Bool

    static func fromEnvironment() -> ProtocolCapabilities {
        let raw = ProcessInfo.processInfo.environment["DYNAMICLAKE_PLUGIN_FEATURES"] ?? ""
        let set = Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        return ProtocolCapabilities(
            supportsNumericText: set.contains("numericText"),
            supportsPresentSneakPeek: set.contains("presentSneakPeek"),
            supportsLake: set.contains("lake")
        )
    }
}

enum PayloadBuilder {
    static let activityID = "battery-charging"

    static func buildSurfaces(
        state: BatteryState,
        settings: PluginSettings,
        caps: ProtocolCapabilities
    ) -> [String: Any] {
        let tint = state.tintColor

        let compactLeft: [String: Any] = [
            "type": "image",
            "source": "sfSymbol",
            "systemImage": "bolt.fill",
            "tint": tint
        ]

        let compactRight: [String: Any]
        if settings.useRingWithPercentInCompact,
           let b64 = RingBadgeRenderer.base64PNG(percent: state.percent, tint: tint) {
            compactRight = [
                "type": "image",
                "source": "inlineData",
                "mimeType": "image/png",
                "base64Data": b64
            ]
        } else if settings.usePercentageInCompact && caps.supportsNumericText {
            compactRight = [
                "type": "text",
                "id": "compact-percent",
                "text": "\(state.percent)%",
                "style": "numeric",
                "tint": tint
            ]
        } else {
            compactRight = [
                "type": "progress",
                "value": state.progressValue,
                "tint": tint
            ]
        }

        let sneakLeft: [String: Any] = [
            "type": "image",
            "source": "sfSymbol",
            "systemImage": "bolt.fill",
            "tint": tint
        ]

        let sneakCenter: [String: Any] = [
            "type": "text",
            "text": state.sneakPeekCenterText,
            "style": "compact",
            "tint": "white"
        ]

        let sneakRight: [String: Any]
        if caps.supportsNumericText {
            sneakRight = [
                "type": "text",
                "id": "percent",
                "text": "\(state.percent)%",
                "style": "numeric",
                "tint": tint
            ]
        } else {
            sneakRight = [
                "type": "progress",
                "value": state.progressValue,
                "tint": tint
            ]
        }

        let extraLeft: [String: Any]
        if settings.useRingWithPercentInCompact,
           let b64 = RingBadgeRenderer.base64PNG(percent: state.percent, tint: tint) {
            extraLeft = [
                "type": "image",
                "source": "inlineData",
                "mimeType": "image/png",
                "base64Data": b64
            ]
        } else {
            extraLeft = [
                "type": "progress",
                "value": state.progressValue,
                "tint": tint
            ]
        }

        return [
            "compactLiveActivity": [
                "leftSlot": compactLeft,
                "rightSlot": compactRight
            ],
            "sneakPeek": [
                "leftSlot": sneakLeft,
                "center": sneakCenter,
                "rightSlot": sneakRight
            ],
            "extraLiveActivity": [
                "leftSlot": extraLeft
            ]
        ]
    }

    static func createCommand(
        requestID: String,
        state: BatteryState,
        settings: PluginSettings,
        caps: ProtocolCapabilities,
        autoPresentSneakPeek: Bool
    ) -> [String: Any] {
        var cmd: [String: Any] = [
            "schemaVersion": 1,
            "requestID": requestID,
            "type": "create",
            "activityID": activityID,
            "title": L10n.activityTitle,
            "priority": settings.apiPriority,
            "size": settings.usePercentageInCompact ? "normal" : "small",
            "surfaces": buildSurfaces(state: state, settings: settings, caps: caps)
        ]
        if autoPresentSneakPeek && settings.showSneakPeekOnConnect && caps.supportsPresentSneakPeek {
            cmd["presentSneakPeek"] = 3
        }
        return cmd
    }

    static func updateCommand(
        requestID: String,
        state: BatteryState,
        settings: PluginSettings,
        caps: ProtocolCapabilities,
        includeLayoutChanges: Bool
    ) -> [String: Any] {
        var cmd: [String: Any] = [
            "schemaVersion": 1,
            "requestID": requestID,
            "type": "update",
            "activityID": activityID,
            "surfaces": buildSurfaces(state: state, settings: settings, caps: caps)
        ]
        if includeLayoutChanges {
            cmd["priority"] = settings.apiPriority
            cmd["size"] = settings.usePercentageInCompact ? "normal" : "small"
        }
        return cmd
    }

    static func dismissCommand(requestID: String) -> [String: Any] {
        return [
            "schemaVersion": 1,
            "requestID": requestID,
            "type": "dismiss",
            "activityID": activityID
        ]
    }

    static func lakeCommand(requestID: String, state: BatteryState) -> [String: Any] {
        let tint = state.tintColor
        return [
            "schemaVersion": 1,
            "requestID": requestID,
            "type": "lake",
            "lake": [
                "leftSlot": [
                    "type": "image",
                    "source": "sfSymbol",
                    "systemImage": "bolt.fill",
                    "tint": tint
                ],
                "title": [
                    "type": "text",
                    "text": "\(L10n.batteryCharging) · \(state.percent)%"
                ],
                "subtitle": [
                    "type": "text",
                    "text": state.lakeSubtitleText
                ],
                "rightSlot": [
                    "type": "progress",
                    "value": state.progressValue,
                    "tint": tint
                ],
                "content": [
                    [
                        "type": "progress",
                        "id": "charge-progress",
                        "value": state.progressValue,
                        "tint": tint,
                        "leftText": "\(state.percent)%",
                        "rightText": "100%"
                    ]
                ]
            ]
        ]
    }
}

// MARK: - Plugin Controller

final class BatteryChargeController {
    private let client: DynamicLakeSocketClient
    private let settingsStore = SettingsStore()
    private let caps = ProtocolCapabilities.fromEnvironment()

    private var requestCounter = 0
    private var isActivityActive = false
    private var lastSentState: BatteryState?
    private var lastSentLiveKey: String?
    private var lastSentLakeKey: String?
    private var lastSentSettings: PluginSettings?
    private var previousACPower: Bool?
    private var briefConnectUntil: Date?
    private var briefDismissWorkItem: DispatchWorkItem?
    private var delayedSneakWorkItem: DispatchWorkItem?
    private var errorBackoffSeconds: Double = 2.0
    private var errorRetryWorkItem: DispatchWorkItem?
    private var isLakeVisible = false
    private var isStopping = false

    private let stateQueue = DispatchQueue(label: "com.dynamiclake.battery-charge.controller")

    init(socketPath: String) {
        self.client = DynamicLakeSocketClient(socketPath: socketPath)

        self.client.onMessage = { [weak self] msg in
            self?.handleIncoming(msg)
        }
        self.client.onDisconnect = { [weak self] in
            self?.handleDisconnect()
        }
    }

    private func nextRequestID(_ prefix: String) -> String {
        requestCounter += 1
        return "\(prefix)-\(requestCounter)"
    }

    func start() {
        stateQueue.async {
            self.ensureConnectedAndSync(forceResend: true)
        }
    }

    func powerSourceChanged() {
        stateQueue.async {
            autoreleasepool {
                self.sync(forceResend: false)
            }
        }
    }

    func periodicTick() {
        stateQueue.async {
            autoreleasepool {
                let settingsChanged = self.settingsStore.reloadIfChanged()
                self.sync(forceResend: settingsChanged)
            }
        }
    }

    func shutdown() {
        stateQueue.sync {
            isStopping = true
            briefDismissWorkItem?.cancel()
            delayedSneakWorkItem?.cancel()
            errorRetryWorkItem?.cancel()
            if isActivityActive && client.isConnected {
                _ = client.send(PayloadBuilder.dismissCommand(requestID: nextRequestID("dismiss")))
                isActivityActive = false
            }
            client.closeSocket()
        }
    }

    private func handleIncoming(_ msg: [String: Any]) {
        guard let type = msg["type"] as? String else { return }
        if type == "ok" || type == "response" {
            stateQueue.async { self.errorBackoffSeconds = 2.0 }
            return
        }
        if type == "error" {
            let reqID = (msg["requestID"] as? String) ?? ""
            let errText = ((msg["error"] as? String) ?? "").lowercased()
            let isMissingActivityError = reqID.hasPrefix("update-") && (
                errText.contains("not found") ||
                errText.contains("unknown") ||
                errText.contains("no active") ||
                errText.contains("does not exist")
            )
            guard isMissingActivityError else { return }

            stateQueue.async {
                guard !self.isStopping, self.isActivityActive else { return }
                self.isActivityActive = false
                self.lastSentLiveKey = nil
                self.errorRetryWorkItem?.cancel()
                let delay = self.errorBackoffSeconds
                self.errorBackoffSeconds = min(60.0, self.errorBackoffSeconds * 2.0)
                let retry = DispatchWorkItem { [weak self] in
                    autoreleasepool {
                        self?.sync(forceResend: true)
                    }
                }
                self.errorRetryWorkItem = retry
                self.stateQueue.asyncAfter(deadline: .now() + delay, execute: retry)
            }
        } else if type == "lakeOpened" {
            stateQueue.async {
                self.isLakeVisible = true
                if self.caps.supportsLake, let state = self.lastSentState, state.shouldShow {
                    _ = self.client.send(PayloadBuilder.lakeCommand(requestID: self.nextRequestID("lake"), state: state))
                }
            }
        } else if type == "lakeClosed" {
            stateQueue.async {
                self.isLakeVisible = false
            }
        }
    }

    private func handleDisconnect() {
        stateQueue.async {
            guard !self.isStopping else { return }
            self.isActivityActive = false
            self.errorRetryWorkItem?.cancel()
            self.errorBackoffSeconds = 2.0
            self.lastSentState = nil
            self.lastSentLiveKey = nil
            self.lastSentLakeKey = nil
            self.scheduleReconnect()
        }
    }

    private func scheduleReconnect() {
        stateQueue.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self = self, !self.isStopping else { return }
            self.ensureConnectedAndSync(forceResend: true)
        }
    }

    private func ensureConnectedAndSync(forceResend: Bool) {
        guard !isStopping else { return }
        if !client.isConnected {
            if !client.connect() {
                scheduleReconnect()
                return
            }
        }
        sync(forceResend: forceResend)
    }

    private func scheduleDelayedSneakPeek(state: BatteryState, settings: PluginSettings) {
        guard settings.showSneakPeekOnConnect && caps.supportsPresentSneakPeek else { return }
        delayedSneakWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isStopping, self.isActivityActive, self.client.isConnected else { return }
            var cmd = PayloadBuilder.updateCommand(
                requestID: self.nextRequestID("sneak"),
                state: state,
                settings: settings,
                caps: self.caps,
                includeLayoutChanges: false
            )
            cmd["presentSneakPeek"] = 3
            _ = self.client.send(cmd)
        }
        delayedSneakWorkItem = work
        stateQueue.asyncAfter(deadline: .now() + 0.30, execute: work)
    }

    private func scheduleBriefDismiss(after seconds: Double) {
        briefDismissWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, !self.isStopping else { return }
            self.briefConnectUntil = nil
            self.sync(forceResend: false)
        }
        briefDismissWorkItem = work
        stateQueue.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func sync(forceResend: Bool) {
        guard !isStopping else { return }
        if !client.isConnected {
            ensureConnectedAndSync(forceResend: true)
            return
        }

        let state = BatteryReader.read()
        let settings = settingsStore.current
        let settingsChanged = (lastSentSettings != nil && lastSentSettings != settings)

        // Detect fresh plug-in transition (Battery -> AC Power) while already at 100% / fully charged
        let justPluggedIn = (previousACPower == false && state.isACPower == true)
        if !state.isACPower {
            briefConnectUntil = nil
            briefDismissWorkItem?.cancel()
        } else if justPluggedIn && !state.shouldShow && settings.showBriefAlertAt100 {
            briefConnectUntil = Date().addingTimeInterval(3.5)
            scheduleBriefDismiss(after: 3.6)
        }
        previousACPower = state.isACPower

        let inBriefConnectWindow = (briefConnectUntil != nil && Date() < briefConnectUntil! && state.isACPower)
        let shouldDisplay = state.shouldShow || inBriefConnectWindow

        let liveKey = "\(state.percent)|\(state.tintColor)|\(state.sneakPeekCenterText)|\(settings.compactStyle)|\(settings.priority)|\(inBriefConnectWindow)"
        let lakeKey = "\(state.percent)|\(state.tintColor)|\(state.lakeSubtitleText)"

        if shouldDisplay {
            if !isActivityActive {
                var cmd = PayloadBuilder.createCommand(
                    requestID: nextRequestID("create"),
                    state: state,
                    settings: settings,
                    caps: caps,
                    autoPresentSneakPeek: false
                )
                if inBriefConnectWindow {
                    cmd["priority"] = "high"
                }
                if client.send(cmd) {
                    isActivityActive = true
                    lastSentState = state
                    lastSentLiveKey = liveKey
                    lastSentSettings = settings
                    scheduleDelayedSneakPeek(state: state, settings: settings)
                    if caps.supportsLake {
                        if client.send(PayloadBuilder.lakeCommand(requestID: nextRequestID("lake"), state: state)) {
                            lastSentLakeKey = lakeKey
                        }
                    }
                }
            } else {
                if forceResend || settingsChanged || lastSentLiveKey != liveKey {
                    let cmd = PayloadBuilder.updateCommand(
                        requestID: nextRequestID("update"),
                        state: state,
                        settings: settings,
                        caps: caps,
                        includeLayoutChanges: settingsChanged
                    )
                    if client.send(cmd) {
                        lastSentLiveKey = liveKey
                        lastSentSettings = settings
                    }
                }
                if caps.supportsLake && (isLakeVisible || forceResend) && lastSentLakeKey != lakeKey {
                    if client.send(PayloadBuilder.lakeCommand(requestID: nextRequestID("lake"), state: state)) {
                        lastSentLakeKey = lakeKey
                    }
                }
                lastSentState = state
            }
        } else {
            delayedSneakWorkItem?.cancel()
            if isActivityActive {
                let cmd = PayloadBuilder.dismissCommand(requestID: nextRequestID("dismiss"))
                _ = client.send(cmd)
                isActivityActive = false
            }
            lastSentState = state
            lastSentLiveKey = nil
            lastSentLakeKey = nil
            lastSentSettings = settings
        }
    }
}

// MARK: - CLI Entry Point

signal(SIGPIPE, SIG_IGN)

let args = CommandLine.arguments
if let idx = args.firstIndex(of: "--preview-badges"), idx + 1 < args.count {
    let dir = URL(fileURLWithPath: args[idx + 1])
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for (pct, tint) in [(8, "red"), (45, "yellow"), (82, "green")] {
        if let png = RingBadgeRenderer.renderPNGData(percent: pct, tint: tint) {
            let fileURL = dir.appendingPathComponent("badge_\(pct)_\(tint).png")
            try? png.write(to: fileURL)
            print("Wrote \(fileURL.path) (\(png.count) bytes)")
        }
    }
    exit(0)
}

if args.contains("--status") {
    let state = BatteryReader.read()
    let settings = PluginSettings()
    let caps = ProtocolCapabilities(supportsNumericText: true, supportsPresentSneakPeek: true, supportsLake: true)
    let summary: [String: Any] = [
        "isACPower": state.isACPower,
        "isCharging": state.isCharging,
        "isCharged": state.isCharged,
        "percent": state.percent,
        "shouldShow": state.shouldShow,
        "tintColor": state.tintColor,
        "timeToFullMinutes": state.timeToFullMinutes as Any,
        "watts": state.watts as Any,
        "sampleCreateCommand": PayloadBuilder.createCommand(
            requestID: "preview-1",
            state: state,
            settings: settings,
            caps: caps,
            autoPresentSneakPeek: true
        )
    ]
    if let data = try? JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys]),
       let str = String(data: data, encoding: .utf8) {
        print(str)
    }
    exit(0)
}

guard let socketPath = ProcessInfo.processInfo.environment["DYNAMICLAKE_JSON_SOCKET"], !socketPath.isEmpty else {
    fputs("Error: DYNAMICLAKE_JSON_SOCKET is not set. Run this plugin from DynamicLake or pass --status to inspect battery readings.\n", stderr)
    exit(1)
}

let controller = BatteryChargeController(socketPath: socketPath)

// Handle SIGTERM / SIGINT cleanly
let sigTermSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
signal(SIGTERM, SIG_IGN)
sigTermSource.setEventHandler {
    controller.shutdown()
    exit(0)
}
sigTermSource.resume()

let sigIntSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
signal(SIGINT, SIG_IGN)
sigIntSource.setEventHandler {
    controller.shutdown()
    exit(0)
}
sigIntSource.resume()

// Register IOKit power source notification on main CFRunLoop (instant reaction to plug/unplug/% changes)
let contextPtr = Unmanaged.passUnretained(controller).toOpaque()
let powerCallback: IOPowerSourceCallbackType = { context in
    guard let context = context else { return }
    let ctrl = Unmanaged<BatteryChargeController>.fromOpaque(context).takeUnretainedValue()
    ctrl.powerSourceChanged()
}

if let runLoopSource = IOPSNotificationCreateRunLoopSource(powerCallback, contextPtr)?.takeRetainedValue() {
    CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)
}

// Lightweight timer (every 5s) to pick up live settings changes and wattage/time updates
let timer = Timer(timeInterval: 5.0, repeats: true) { _ in
    controller.periodicTick()
}
RunLoop.main.add(timer, forMode: .common)

controller.start()
CFRunLoopRun()
