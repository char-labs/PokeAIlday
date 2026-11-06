import SwiftUI

struct StarterInvitationView: View {
    var body: some View {
        VStack(spacing: 4) {
            StarterBriefcaseArtwork(selected: 0, elapsed: 0, reducedMotion: true)
                .scaleEffect(0.18)
                .frame(width: 94, height: 52)
                .clipped()
            Text("첫 포켓몬 고르기")
                .font(HGSS.font(12))
                .foregroundStyle(HGSS.ink)
                .padding(.horizontal, 4)
                .background(HGSS.paper)
        }
        .frame(width: 104, height: 88)
    }
}
