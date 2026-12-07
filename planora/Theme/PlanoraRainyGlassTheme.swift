import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension Notification.Name {
    static let planoraAppearanceDidChange = Notification.Name("planora.appearance.didChange")
}

private func rainyL10n(_ zh: String, _ en: String) -> String {
    let preferred = Locale.preferredLanguages.first?.lowercased() ?? Locale.current.language.languageCode?.identifier.lowercased() ?? "zh"
    return preferred.hasPrefix("en") ? en : zh
}

enum PlanoraRainyGlassMode: String, Codable, CaseIterable, Identifiable {
    case auto
    case alwaysOn
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: rainyL10n("自动（低分当日开启）", "Auto (Low Grade Today)")
        case .alwaysOn: rainyL10n("始终开启", "Always On")
        case .off: rainyL10n("关闭", "Off")
        }
    }

    var shortTitle: String {
        switch self {
        case .auto: rainyL10n("自动", "Auto")
        case .alwaysOn: rainyL10n("开启", "On")
        case .off: rainyL10n("关闭", "Off")
        }
    }
}

enum PlanoraRainIntensity: String, Codable, CaseIterable, Identifiable {
    case light
    case moderate
    case heavy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: rainyL10n("小雨", "Light Rain")
        case .moderate: rainyL10n("中雨", "Moderate Rain")
        case .heavy: rainyL10n("大雨", "Heavy Rain")
        }
    }

    var dropCount: Int {
        switch self {
        case .light: 22
        case .moderate: 44
        case .heavy: 84
        }
    }

    var streakCount: Int {
        switch self {
        case .light: 6
        case .moderate: 14
        case .heavy: 28
        }
    }

    var speedMultiplier: Double {
        switch self {
        case .light: 0.72
        case .moderate: 1.0
        case .heavy: 1.52
        }
    }

    var fogOpacity: Double {
        switch self {
        case .light: 0.32
        case .moderate: 0.42
        case .heavy: 0.50
        }
    }

    var shaderRainAmount: Float {
        switch self {
        case .light: 0.38
        case .moderate: 0.70
        case .heavy: 1.0
        }
    }

    var condensationTextureOpacity: Double {
        switch self {
        case .light: 0.26
        case .moderate: 0.34
        case .heavy: 0.42
        }
    }

    static func random(using generator: inout some RandomNumberGenerator) -> PlanoraRainIntensity {
        let cases = PlanoraRainIntensity.allCases
        return cases[Int.random(in: 0..<cases.count, using: &generator)]
    }
}

enum PlanoraRainIntensityPreference: String, Codable, CaseIterable, Identifiable {
    case auto
    case light
    case moderate
    case heavy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: rainyL10n("自动/随机", "Auto / Random")
        case .light: rainyL10n("小雨", "Light")
        case .moderate: rainyL10n("中雨", "Moderate")
        case .heavy: rainyL10n("大雨", "Heavy")
        }
    }

    var fixedIntensity: PlanoraRainIntensity? {
        switch self {
        case .auto: nil
        case .light: .light
        case .moderate: .moderate
        case .heavy: .heavy
        }
    }
}

struct PlanoraRainyGlassState: Codable, Equatable {
    var mode: PlanoraRainyGlassMode = .auto
    var intensityPreference: PlanoraRainIntensityPreference = .auto
    var autoTriggeredDateKey: String?
    var autoTriggeredIntensity: PlanoraRainIntensity?
    var autoTriggeredSubject: String?
    var autoTriggeredScore: String?

    static func dayKey(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    var sanitizedForTrigger: PlanoraRainyGlassState {
        guard let rawScore = autoTriggeredScore,
              let parsed = PlanoraLowGradeDetector.extractNumericGrade(
                from: rawScore,
                earned: nil,
                possible: nil
              ),
              parsed > 4.0 else {
            return self
        }
        var copy = self
        copy.autoTriggeredDateKey = nil
        copy.autoTriggeredIntensity = nil
        copy.autoTriggeredSubject = nil
        copy.autoTriggeredScore = nil
        return copy
    }

    func isActive(on date: Date = Date()) -> Bool {
        let state = sanitizedForTrigger
        switch state.mode {
        case .alwaysOn:
            return true
        case .off:
            return false
        case .auto:
            return state.autoTriggeredDateKey == Self.dayKey(for: date)
        }
    }

    var isActiveToday: Bool {
        isActive()
    }

    var effectiveIntensity: PlanoraRainIntensity {
        intensityPreference.fixedIntensity ?? autoTriggeredIntensity ?? .moderate
    }

    var statusDescription: String {
        if mode == .off {
            return rainyL10n("已手动关闭雨雾玻璃外观。", "Rainy fog glass is turned off.")
        }
        if mode == .alwaysOn {
            return rainyL10n(
                "已手动启用 · 当前雨量：\(effectiveIntensity.title)。",
                "Manually enabled · \(effectiveIntensity.title)."
            )
        }
        if isActiveToday {
            let subjectPart = autoTriggeredSubject.map { " · \($0)" } ?? ""
            let scorePart = autoTriggeredScore.map { " (\($0))" } ?? ""
            return rainyL10n(
                "今日因新增低分自动开启\(subjectPart)\(scorePart) · 雨量：\(effectiveIntensity.title)。",
                "Active today from low grade\(subjectPart)\(scorePart) · \(effectiveIntensity.title)."
            )
        }
        return rainyL10n(
            "待命中：检测到科目新增 ≤4 分时将在当日开启（1–2 分为大雨）。",
            "Standby: activates for the day when a new grade ≤ 4 is synced (1–2 triggers heavy rain)."
        )
    }
}

enum PlanoraLowGradeDetector {
    static let signaturesStorageKey = "planora.rainy.grade-signatures.v2"

    struct GradeSample: Equatable {
        let id: String
        let subject: String
        let gradeText: String?
        let scoreEarned: Double?
        let scorePossible: Double?
    }

    struct DetectionResult: Equatable {
        let intensity: PlanoraRainIntensity
        let subject: String
        let scoreDisplay: String
        let lowestNumeric: Double
    }

    static func extractNumericGrade(
        from rawText: String?,
        earned: Double?,
        possible: Double?
    ) -> Double? {
        if let rawText {
            let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, trimmed != "-", trimmed != "—", !trimmed.contains("%") {
                // Parse IB/GPA scale grades first (e.g., "5", "4/7", "2 / 7") so raw quiz points
                // like earned=3, possible=5 never override a level "5" final grade.
                let pattern = #"^(\d+(?:\.\d+)?)\s*(?:/\s*(\d+(?:\.\d+)?))?\s*(?:分|pts?)?$"#
                if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                   let match = regex.firstMatch(
                    in: trimmed,
                    range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
                   ),
                   let scoreRange = Range(match.range(at: 1), in: trimmed),
                   let numeric = Double(trimmed[scoreRange]),
                   numeric.isFinite,
                   numeric >= 0 {
                    if let denomRange = Range(match.range(at: 2), in: trimmed),
                       let denom = Double(trimmed[denomRange]),
                       denom != 7,
                       denom != 8 {
                        return nil
                    }
                    return numeric
                }
            }
        }

        if let earned, earned.isFinite, earned >= 0 {
            if let possible, possible != 7, possible != 8 {
                return nil
            }
            return earned
        }

        return nil
    }

    @discardableResult
    static func evaluateUpdate(
        records: [GradeSample],
        storage: UserDefaults = .standard,
        randomIntensity: (() -> PlanoraRainIntensity)? = nil
    ) -> DetectionResult? {
        let existingStored = storage.dictionary(forKey: signaturesStorageKey) as? [String: String]
        var stored = existingStored ?? [:]
        var lowestHit: (sample: GradeSample, numeric: Double, display: String)?

        for sample in records {
            guard let numeric = extractNumericGrade(
                from: sample.gradeText,
                earned: sample.scoreEarned,
                possible: sample.scorePossible
            ) else {
                continue
            }

            let signature = String(format: "%.3f", numeric)
            let previous = stored[sample.id]
            stored[sample.id] = signature

            // First sync establishes historical baseline without triggering Rainy Glass retroactively.
            guard existingStored != nil, previous != signature, numeric <= 4.0 else {
                continue
            }

            let displayText = sample.gradeText?.trimmingCharacters(in: .whitespacesAndNewlines)
            let display = (displayText?.isEmpty == false)
                ? displayText!
                : (numeric == floor(numeric) ? "\(Int(numeric))" : String(format: "%.1f", numeric))

            if let current = lowestHit {
                if numeric < current.numeric {
                    lowestHit = (sample, numeric, display)
                }
            } else {
                lowestHit = (sample, numeric, display)
            }
        }

        storage.set(stored, forKey: signaturesStorageKey)

        guard let hit = lowestHit else {
            return nil
        }

        let intensity: PlanoraRainIntensity
        if hit.numeric <= 2.0 {
            intensity = .heavy
        } else if let randomIntensity {
            intensity = randomIntensity()
        } else {
            var rng = SystemRandomNumberGenerator()
            intensity = PlanoraRainIntensity.random(using: &rng)
        }

        return DetectionResult(
            intensity: intensity,
            subject: hit.sample.subject,
            scoreDisplay: hit.display,
            lowestNumeric: hit.numeric
        )
    }
}

enum PlanoraRainyGlassController {
    @discardableResult
    static func applyLowGradeTrigger(
        _ detection: PlanoraLowGradeDetector.DetectionResult,
        date: Date = Date()
    ) -> PlanoraAppearanceSettings {
        var settings = PlanoraAppearanceStorage.load()
        let today = PlanoraRainyGlassState.dayKey(for: date)
        let alreadyTriggeredToday = settings.rainyGlass.autoTriggeredDateKey == today

        settings.rainyGlass.autoTriggeredDateKey = today
        settings.rainyGlass.autoTriggeredSubject = detection.subject
        settings.rainyGlass.autoTriggeredScore = detection.scoreDisplay

        if detection.intensity == .heavy || !alreadyTriggeredToday || settings.rainyGlass.autoTriggeredIntensity == nil {
            settings.rainyGlass.autoTriggeredIntensity = detection.intensity
        }

        PlanoraAppearanceStorage.save(settings)
        NotificationCenter.default.post(name: .planoraAppearanceDidChange, object: nil)
        return settings
    }
}

@MainActor
enum PlanoraRainyPhotoCache {
    #if canImport(AppKit)
    private static var cache: [String: NSImage] = [:]
    static func image(named resourceName: String) -> NSImage? {
        if let cached = cache[resourceName] { return cached }
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: "jpg"),
              let img = NSImage(contentsOf: url) else {
            return nil
        }
        cache[resourceName] = img
        return img
    }
    #elseif canImport(UIKit)
    private static var cache: [String: UIImage] = [:]
    static func image(named resourceName: String) -> UIImage? {
        if let cached = cache[resourceName] { return cached }
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: "jpg"),
              let img = UIImage(contentsOfFile: url.path) else {
            return nil
        }
        cache[resourceName] = img
        return img
    }
    #endif

    static func swiftUIImage(named resourceName: String, fallback assetFallback: String) -> Image {
        #if canImport(AppKit)
        if let nsImage = image(named: resourceName) {
            return Image(nsImage: nsImage)
        }
        #elseif canImport(UIKit)
        if let uiImage = image(named: resourceName) {
            return Image(uiImage: uiImage)
        }
        #endif
        return Image(assetFallback)
    }

    private static var hasPrewarmed = false
    static func prewarm() {
        guard !hasPrewarmed else { return }
        hasPrewarmed = true
        let names = ["rainy_forest_day", "rainy_city_night", "rainy_glass_texture"]
        let urls = names.compactMap { name in
            Bundle.main.url(forResource: name, withExtension: "jpg").map { (name, $0) }
        }
        guard !urls.isEmpty else { return }
        Task.detached(priority: .utility) {
            for (name, url) in urls {
                #if canImport(AppKit)
                guard let img = NSImage(contentsOf: url) else { continue }
                await MainActor.run {
                    if cache[name] == nil { cache[name] = img }
                }
                #elseif canImport(UIKit)
                guard let img = UIImage(contentsOfFile: url.path) else { continue }
                await MainActor.run {
                    if cache[name] == nil { cache[name] = img }
                }
                #endif
            }
        }
    }

    static func evict() {
        cache.removeAll()
        hasPrewarmed = false
    }
}

struct PlanoraRainyGlassBackdrop: View {
    static func prewarmAssets() {
        PlanoraRainyPhotoCache.prewarm()
    }

    static func releaseAssets() {
        PlanoraRainyPhotoCache.evict()
    }

    let intensity: PlanoraRainIntensity
    var previewElapsed: TimeInterval? = nil

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        GeometryReader { proxy in
            let safeSize = CGSize(
                width: max(proxy.size.width, 1),
                height: max(proxy.size.height, 1)
            )
            Group {
                if let previewElapsed {
                    shaderWindowStack(size: safeSize, elapsed: previewElapsed, isDark: isDark)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { timeline in
                        let elapsed = timeline.date.timeIntervalSinceReferenceDate
                            .truncatingRemainder(dividingBy: 3600.0)
                        shaderWindowStack(size: safeSize, elapsed: elapsed, isDark: isDark)
                    }
                }
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func shaderWindowStack(size: CGSize, elapsed: TimeInterval, isDark: Bool) -> some View {
        let resourceName = isDark ? "rainy_city_night" : "rainy_forest_day"
        let assetFallback = isDark ? "RainyCityNight" : "RainyForestDay"

        ZStack {
            resolvedBundlePhoto(resourceName: resourceName, assetFallback: assetFallback)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()

            // Real DSLR condensation bead texture composited into the window pane before refraction.
            resolvedBundlePhoto(resourceName: "rainy_glass_texture", assetFallback: "RainyGlassTexture")
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
                .blendMode(.overlay)
                .opacity(intensity.condensationTextureOpacity * (isDark ? 0.85 : 1.0))
        }
        .compositingGroup()
        .drawingGroup(opaque: true)
        .layerEffect(
            ShaderLibrary.rainyWindow(
                .float2(Float(size.width), Float(size.height)),
                .float(Float(elapsed)),
                .float(intensity.shaderRainAmount),
                .float(isDark ? 1.0 : 0.0)
            ),
            maxSampleOffset: CGSize(width: 48, height: 48)
        )
        .overlay {
            // Soft outer optical window depth keeping foreground UI labels and icons crisp.
            LinearGradient(
                colors: isDark
                    ? [
                        Color(red: 0.04, green: 0.07, blue: 0.12).opacity(intensity.fogOpacity * 0.35),
                        Color(red: 0.05, green: 0.08, blue: 0.13).opacity(intensity.fogOpacity * 0.22),
                    ]
                    : [
                        Color(red: 0.91, green: 0.94, blue: 0.93).opacity(intensity.fogOpacity * 0.36),
                        Color(red: 0.88, green: 0.91, blue: 0.90).opacity(intensity.fogOpacity * 0.22),
                    ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }

    private func resolvedBundlePhoto(resourceName: String, assetFallback: String) -> Image {
        PlanoraRainyPhotoCache.swiftUIImage(named: resourceName, fallback: assetFallback)
    }
}
