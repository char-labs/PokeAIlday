import SwiftUI

/// Source blackout.c uses a white top screen with an unframed200×120 DS-pixel text window.
struct HGSSDefeatScene: View {
    let message: String
    var blackOpacity = 0.0
    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Color.white
                Text(message).font(HGSS.text()).foregroundStyle(HGSS.ink)
                    .multilineTextAlignment(.center).lineSpacing(4)
                    .frame(width: 400, height: 240, alignment: .top)
                    .offset(x: 64, y: 80)
                Text("▼").font(HGSS.text(.secondary)).foregroundStyle(HGSS.ink)
                    .position(x: 472, y: 352)
            }.frame(width: 512, height: 384)
            Color.black.frame(width: 512, height: 384)
        }
        .overlay(Color.black.opacity(blackOpacity).allowsHitTesting(false))
        .frame(width: 512, height: 768)
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(message)
    }
}
