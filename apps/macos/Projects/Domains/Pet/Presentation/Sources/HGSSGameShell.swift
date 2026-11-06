import SwiftUI

/// Custom chrome surrounds, but never shrinks, the DS canvas.
struct HGSSGameShell<Content: View>: View {
    static var size: CGSize { CGSize(width: 332.5, height: 270) }
    @State private var showsKeyboardHelp = false
    private let content: Content
    private let onClose: () -> Void
    private let dualScreen: Bool
    private let displayScale: CGFloat
    private var canvasHeight: CGFloat { dualScreen ? 768 : 384 }
    private var renderedSize: CGSize {
        dualScreen ? HGSSBattlePanelMetrics.size(scale: displayScale) : Self.size
    }
    private let bezel = Color(red: 0.08, green: 0.29, blue: 0.30)

    init(onClose: @escaping () -> Void, dualScreen: Bool = false, displayScale: CGFloat = 0.625,
         @ViewBuilder content: () -> Content) {
        self.onClose = onClose
        self.dualScreen = dualScreen
        self.displayScale = dualScreen ? (displayScale >= 1 ? 1 : 0.5) : displayScale
        self.content = content()
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            HGSSFrame(radius: HGSS.Radius.shell).fill(Color.black.opacity(0.32))
                .frame(width: 528, height: canvasHeight + 44).offset(x: 4, y: 4)
            HGSSFrame(radius: HGSS.Radius.shell).fill(bezel).frame(width: 528, height: canvasHeight + 44)
                .overlay { HGSSFrame(radius: HGSS.Radius.shell).stroke(HGSS.ink, lineWidth: 2) }
                .overlay { HGSSFrame(radius: HGSS.Radius.shell).stroke(HGSS.aqua.opacity(0.55), lineWidth: 2).padding(4) }
            HStack(spacing: 8) {
                HGSSBallMark(pixelScale: 2).frame(width: 20, height: 20)
                    .accessibilityHidden(true)
                Text("PokeAIlday").font(HGSS.font(18, bold: true))
                    .foregroundStyle(HGSS.paper)
                Spacer(minLength: 8)
                Text("방향키 이동 · Enter 선택").font(HGSS.font(12)).foregroundStyle(HGSS.paper)
                    .accessibilityHidden(true)
                Button { showsKeyboardHelp.toggle() } label: {
                    Text("?").font(HGSS.font(18, bold: true)).foregroundStyle(HGSS.paper).frame(width: 28, height: 28)
                }
                .buttonStyle(PixelCloseButtonStyle())
                .accessibilityLabel("키보드 조작 안내")
                .help("키보드 안내 · ? 또는 F1")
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
                .accessibilityLabel("펫 화면 닫기")
                .help("닫기 · Esc")
                .keyboardShortcut(.escape, modifiers: [])
            }
            .frame(width: 512, height: 28)
            .offset(x: 8, y: 8)
            content.frame(width: 512, height: canvasHeight)
                .clipShape(HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0))
                .offset(x: 8, y: 36)
            if showsKeyboardHelp {
                HGSSKeyboardHelp(onClose: { showsKeyboardHelp = false }).offset(x: 8, y: 36)
            }
        }
        .frame(width: 532, height: canvasHeight + 48, alignment: .topLeading)
        .scaleEffect(displayScale, anchor: .topLeading)
        .frame(width: renderedSize.width, height: renderedSize.height, alignment: .topLeading)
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
