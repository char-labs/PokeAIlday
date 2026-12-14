import PetDomain
import SwiftUI

/// One measurement is shared by the SwiftUI shell and its native panel.
struct HGSSGameShellMetrics {
    let dualScreen: Bool
    let displayScale: CGFloat

    init(dualScreen: Bool, displayScale: CGFloat = 0.625) {
        self.dualScreen = dualScreen
        self.displayScale = displayScale
    }
    var canvas: CGSize { CGSize(width: 512, height: dualScreen ? 768 : 384) }
    var unscaledSize: CGSize { CGSize(width: 532, height: canvas.height + 48) }
    var size: CGSize { CGSize(width: unscaledSize.width * displayScale, height: unscaledSize.height * displayScale) }
    var contentRect: CGRect { CGRect(origin: CGPoint(x: 8, y: 36), size: canvas) }
    static let bezel = Color(red: 0.08, green: 0.29, blue: 0.30)
}

/// A panel window dragged larger than the game screen: the screen sits in the middle of one bezel, like a browser
/// window around a fixed-ratio picture.
struct HGSSGameShellMargin<Shell: View>: View {
    let isVisible: Bool
    @ViewBuilder let shell: () -> Shell

    var body: some View {
        shell()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if isVisible {
                    HGSSFrame(radius: HGSS.Radius.shell).fill(HGSSGameShellMetrics.bezel)
                        .overlay { HGSSFrame(radius: HGSS.Radius.shell).stroke(HGSS.ink, lineWidth: 2) }
                }
            }
    }
}

/// Custom chrome surrounds, but never shrinks, the DS canvas.
struct HGSSGameShell<Content: View>: View {
    static var size: CGSize { HGSSGameShellMetrics(dualScreen: false).size }
    @State private var showsKeyboardHelp = false
    private let content: Content
    private let onClose: () -> Void
    private let metrics: HGSSGameShellMetrics
    private var canvasHeight: CGFloat { metrics.canvas.height }

    init(onClose: @escaping () -> Void, dualScreen: Bool = false, displayScale: CGFloat = 0.625,
         @ViewBuilder content: () -> Content) {
        self.onClose = onClose
        metrics = HGSSGameShellMetrics(dualScreen: dualScreen, displayScale: displayScale)
        self.content = content()
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            HGSSFrame(radius: HGSS.Radius.shell).fill(Color.black.opacity(0.32))
                .frame(width: 528, height: canvasHeight + 44).offset(x: 4, y: 4)
            HGSSFrame(radius: HGSS.Radius.shell).fill(HGSSGameShellMetrics.bezel).frame(width: 528, height: canvasHeight + 44)
                .overlay { HGSSFrame(radius: HGSS.Radius.shell).stroke(HGSS.ink, lineWidth: 2) }
                .overlay { HGSSFrame(radius: HGSS.Radius.shell).stroke(HGSS.aqua.opacity(0.55), lineWidth: 2).padding(4) }
            HStack(spacing: 8) {
                HGSSBallMark(pixelScale: 2).frame(width: 20, height: 20)
                    .accessibilityHidden(true)
                Text("PokeAIlday").font(HGSS.font(18, bold: true))
                    .foregroundStyle(HGSS.paper)
                Spacer(minLength: 8)
                Text(L10n.t("방향키 이동 · Enter 선택")).font(HGSS.font(12)).foregroundStyle(HGSS.paper)
                    .accessibilityHidden(true)
                Button { showsKeyboardHelp.toggle() } label: {
                    Text("?").font(HGSS.font(18, bold: true)).foregroundStyle(HGSS.paper).frame(width: 28, height: 28)
                }
                .buttonStyle(PixelCloseButtonStyle())
                .accessibilityLabel(L10n.t("키보드 조작 안내"))
                .help(L10n.t("키보드 안내 · ? 또는 F1"))
                Button(action: onClose) {
                    Canvas { context, size in
                        let cell: CGFloat = 2
                        for i in 0..<5 {
                            for x in Set([i, 4 - i]) {
                                context.fill(Path(CGRect(x: CGFloat(x) * cell, y: CGFloat(i) * cell,
                                                         width: cell, height: cell)), with: .color(HGSS.paper))
                            }
                        }
                    }
                    .frame(width: 10, height: 10)
                    .frame(width: 44, height: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PixelCloseButtonStyle())
                .accessibilityLabel(L10n.t("펫 화면 닫기"))
                .help(L10n.t("닫기 · Esc"))
                .keyboardShortcut(.escape, modifiers: [])
            }
            .frame(width: 512, height: 28)
            .offset(x: 8, y: 8)
            content.frame(width: metrics.canvas.width, height: canvasHeight, alignment: .topLeading)
                .clipShape(HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0))
                .offset(x: 8, y: 36)
            if showsKeyboardHelp {
                HGSSKeyboardHelp(onClose: { showsKeyboardHelp = false }).offset(x: 8, y: 36)
            }
        }
        .frame(width: metrics.unscaledSize.width, height: metrics.unscaledSize.height, alignment: .topLeading)
        .scaleEffect(metrics.displayScale, anchor: .topLeading)
        .frame(width: metrics.size.width, height: metrics.size.height, alignment: .topLeading)
        .environment(\.colorScheme, .light)
        .gameKeyboard(priority: 300) { key in
            if key == .help { showsKeyboardHelp.toggle(); return true }
            if showsKeyboardHelp {
                if key == .cancel || key == .back { showsKeyboardHelp = false }
                return key != .pocket(backwards: false) && key != .pocket(backwards: true)
            }
            return false
        }
    }
}

private struct PixelCloseButtonStyle: ButtonStyle {
    @State private var isHovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? HGSS.coral : isHovered ? HGSS.darkGreen : .clear, in: HGSSFrame())
            .overlay { HGSSFrame().stroke(HGSS.aqua.opacity(isHovered ? 1 : 0.4), lineWidth: 2) }
            .offset(y: configuration.isPressed ? 2 : 0)
            .onHover { isHovered = $0 }
    }
}
