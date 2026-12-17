import SwiftUI

// Adapted from FlyEQ (https://github.com/janhurn9400/FlyEQ),
// Sources/Sharing/PresetCard.swift "AuraBlobs", GPL-3.0.
// Five soft colour blobs drift on slow Lissajous paths over a dark base.

struct AuraTheme {
    let colors: [Color]

    /// Diagonal teal-to-coral, sampled along the app icon's gradient.
    static let studio = AuraTheme(colors: [
        Self.c(0x18879B), Self.c(0xF84A32), Self.c(0x4C8493),
        Self.c(0xEF4E3A), Self.c(0x9C7578),
    ])

    private static func c(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255,
              green: Double(hex >> 8 & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255)
    }
}

/// Full-screen aura for app pages: blobs on a dark base with a veil so text stays legible.
struct AuraBackground: View {
    var veilOpacity: Double = 0.4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            AuraBlobs(theme: .studio, reduceMotion: reduceMotion)
            Color.black.opacity(veilOpacity)
        }
        .ignoresSafeArea()
    }
}

struct AuraBlobs: View {
    let theme: AuraTheme
    var reduceMotion = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            blobs(context.date.timeIntervalSinceReferenceDate * 2.6)
        }
    }

    private static let base = Color(red: 0.045, green: 0.065, blue: 0.07)

    /// Five blobs, each on its own slow Lissajous path.
    private static let paths: [(sx: Double, sy: Double, ox: Double, oy: Double, size: Double)] = [
        (0.21, 0.17, 0.0, 1.3, 0.85), (0.16, 0.23, 2.1, 0.4, 0.7), (0.26, 0.19, 4.0, 2.6, 0.75),
        (0.18, 0.29, 5.3, 3.7, 0.6), (0.23, 0.14, 1.2, 5.1, 0.65),
    ]

    private func blobs(_ t: Double) -> some View {
        GeometryReader { geometry in
            let dimension = max(geometry.size.width, geometry.size.height)
            ZStack {
                Self.base
                driftingCircles(t: t, size: geometry.size, dimension: dimension)
                    .opacity(0.6)
                    .blur(radius: dimension * 0.15)
            }
            .drawingGroup()
        }
        .clipped()
    }

    private func driftingCircles(t: Double, size: CGSize, dimension: CGFloat) -> some View {
        ZStack {
            ForEach(Self.paths.indices, id: \.self) { index in
                circle(index: index, t: t, size: size, dimension: dimension)
            }
        }
    }

    private func circle(index: Int, t: Double, size: CGSize, dimension: CGFloat) -> some View {
        let path = Self.paths[index]
        let diameter = dimension * path.size * 0.8
        let x = size.width * (0.5 + 0.38 * sin(t * path.sx + path.ox))
        let y = size.height * (0.5 + 0.38 * cos(t * path.sy + path.oy))
        return Circle()
            // Every colour is used, so the coral as well as the teal reaches the canvas.
            .fill(theme.colors[index % theme.colors.count])
            .frame(width: diameter, height: diameter)
            .position(x: x, y: y)
    }
}
