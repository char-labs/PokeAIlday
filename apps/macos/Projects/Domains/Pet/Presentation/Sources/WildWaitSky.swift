import Foundation

/// The meadow's sky and light for one moment of the day (spec 2026-12-03-field-time-of-day). App colours, no HGSS source.
struct WildWaitSky: Equatable {
    /// Six sky bands, top to horizon.
    var bands: [UInt32]
    var cloud: UInt32, cloudShade: UInt32
    var mountain: UInt32, mountainLight: UInt32, snow: UInt32
    /// Sun centre and radius in grid pixels; it sinks behind the mountains outside the day.
    var sunX: Double, sunY: Double, sunRadius: Double, sunAmount: Double
    var sunColor: UInt32, sunGlow: UInt32
    var moon: Double, stars: Double
    /// Colour laid over the ground (hills, trees, meadow, grass); the lead, HUD and tray are never tinted.
    var tint: UInt32, tintAmount: Double

    static let day = Self(
        bands: [0x4F97DA, 0x5FA6E2, 0x74B5E8, 0x8DC4EC, 0xA9D3EF, 0xC7E3F1], cloud: 0xF6FBFF, cloudShade: 0xD6E7F3,
        mountain: 0x8EAFCF, mountainLight: 0xAAC5DE, snow: 0xF2F7FB,
        sunX: 132, sunY: 18, sunRadius: 8, sunAmount: 1, sunColor: 0xFFF3B0, sunGlow: 0xFFF8D8,
        moon: 0, stars: 0, tint: 0x000000, tintAmount: 0)
    /// The sun sets and rises in the middle valley, between the lead and the progress box that would hide it.
    static let dusk = Self(
        bands: [0x3B3F7A, 0x6A4C8C, 0xB45A7E, 0xE8786A, 0xF5A15E, 0xFAC66E], cloud: 0xF7B58A, cloudShade: 0xC9707A,
        mountain: 0x6C5A86, mountainLight: 0x8A6C92, snow: 0xF3C6B4,
        sunX: 136, sunY: 40, sunRadius: 11, sunAmount: 1, sunColor: 0xFF9A3C, sunGlow: 0xFFD27A,
        moon: 0, stars: 0, tint: 0xE0683A, tintAmount: 0.22)
    static let night = Self(
        bands: [0x0B1030, 0x111A40, 0x18244F, 0x1F2E5C, 0x283A68, 0x324670], cloud: 0x3A4A74, cloudShade: 0x2A365C,
        mountain: 0x25304F, mountainLight: 0x2E3B5C, snow: 0x8C9BBE,
        sunX: 128, sunY: 84, sunRadius: 10, sunAmount: 0, sunColor: 0xFF9A3C, sunGlow: 0xFFD27A,
        moon: 1, stars: 1, tint: 0x0A1238, tintAmount: 0.55)
    /// Cool blue above, a thin peach line at the horizon, so it never reads as dusk.
    static let dawn = Self(
        bands: [0x1E2A5A, 0x2E3F78, 0x4C5C96, 0x7F86B4, 0xC9A9C0, 0xF6CDB0], cloud: 0xD8D4EC, cloudShade: 0x9C9CC4,
        mountain: 0x4E5E8C, mountainLight: 0x6A79A6, snow: 0xC9D2EA,
        sunX: 128, sunY: 50, sunRadius: 9, sunAmount: 1, sunColor: 0xFFD9A0, sunGlow: 0xFFE9C8,
        moon: 0, stars: 0.5, tint: 0x2A3A7A, tintAmount: 0.35)

    /// HGSS time-of-day hours (4–17 day, 17–20 evening, 20–4 night) with the first two morning hours as dawn.
    static let schedule: [(start: Double, sky: Self)] = [(4, .dawn), (6, .day), (17, .dusk), (20, .night)]
    /// Hours either side of each boundary over which the two skies mix.
    static let fade = 0.25

    static func at(hour: Double) -> Self {
        for (index, entry) in schedule.enumerated() where abs(hour - entry.start) < fade {
            let before = schedule[(index + schedule.count - 1) % schedule.count].sky
            return before.mixed(with: entry.sky, (hour - entry.start + fade) / (2 * fade))
        }
        return schedule.last { $0.start <= hour }?.sky ?? .night
    }

    /// The hour (with minutes) in the Mac's time zone, which follows its location when set automatically.
    static func hour(of date: Date, calendar: Calendar = .current) -> Double {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60 + Double(parts.second ?? 0) / 3_600
    }

    func mixed(with other: Self, _ f: Double) -> Self {
        func d(_ a: Double, _ b: Double) -> Double { a + (b - a) * f }
        func c(_ a: UInt32, _ b: UInt32) -> UInt32 {
            [16, 8, 0].reduce(0) { result, shift in
                let value = d(Double(a >> shift & 0xFF), Double(b >> shift & 0xFF)).rounded()
                return result | UInt32(value) << shift
            }
        }
        return Self(
            bands: zip(bands, other.bands).map(c), cloud: c(cloud, other.cloud), cloudShade: c(cloudShade, other.cloudShade),
            mountain: c(mountain, other.mountain), mountainLight: c(mountainLight, other.mountainLight), snow: c(snow, other.snow),
            sunX: d(sunX, other.sunX), sunY: d(sunY, other.sunY), sunRadius: d(sunRadius, other.sunRadius),
            sunAmount: d(sunAmount, other.sunAmount), sunColor: c(sunColor, other.sunColor), sunGlow: c(sunGlow, other.sunGlow),
            moon: d(moon, other.moon), stars: d(stars, other.stars), tint: c(tint, other.tint), tintAmount: d(tintAmount, other.tintAmount))
    }
}
