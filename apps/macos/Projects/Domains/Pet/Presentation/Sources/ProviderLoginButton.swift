import PetDomain
import SwiftUI

struct ProviderLoginButton<Icon: View>: View {
    let providerName: String
    let isLoading: Bool
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                icon().frame(width: 32, height: 32).accessibilityHidden(true)
                Text(isLoading ? L10n.t("연결 중…") : L10n.t("{providerName}로 계속하기", ["providerName": providerName]))
                Spacer(minLength: 4)
                if isLoading { ProgressView().controlSize(.small) }
                else { Text("▶").accessibilityHidden(true) }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(HGSSButtonStyle())
        .disabled(isLoading)
        .accessibilityLabel(L10n.t("{providerName} 로그인 및 동기화", ["providerName": providerName]))
    }
}

struct PixelGitHubIcon: View {
    private let pixels = [
        "0000000000000000",
        "0001100000011000",
        "0001111111111000",
        "0011111111111100",
        "0111111111111110",
        "0111111111111110",
        "0111111111111110",
        "0011111111111100",
        "0001111111111000",
        "0000011111100000",
        "0110011111100000",
        "0011011111100000",
        "0001111111100000",
        "0000011111100000",
        "0000011001100000",
        "0000000000000000",
    ]
    var body: some View {
        Canvas { context, size in
            let cell = min(size.width, size.height) / 16
            for (y, row) in pixels.enumerated() {
                for (x, pixel) in row.enumerated() where pixel == "1" {
                    context.fill(Path(CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell,
                                             width: cell, height: cell)), with: .color(.white))
                }
            }
        }
    }
}
