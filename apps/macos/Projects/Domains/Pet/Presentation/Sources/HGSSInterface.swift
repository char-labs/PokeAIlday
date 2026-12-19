import PetDomain
import SwiftUI

enum HGSS {
    /// One DS logical pixel occupies two macOS points, independent of Retina backing scale.
    static func ds(_ pixels: CGFloat) -> CGFloat { pixels * 2 }
    /// Nine-slice DS-pixel art drawn at `size` points, in DS pixels: the `inset`-pixel corners are copied and the edges
    /// and middle repeat with nearest-neighbour pixels. Shown with plain `resizable()`, because macOS 14 drew
    /// `resizable(capInsets:)` caps at about half size (thin borders on the summary, PC buttons and field windows).
    static func nineSlice(_ image: NSImage, size: CGSize, inset: Int) -> NSImage? {
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let width = max(Int((size.width / ds(1)).rounded()), 2 * inset), height = max(Int((size.height / ds(1)).rounded()), 2 * inset)
        let sw = source.width, sh = source.height
        guard sw > 2 * inset, sh > 2 * inset,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .none
        // Columns and rows of the art (top-left origin) and where each lands in the result.
        let from = [(0, inset), (inset, sw - 2 * inset), (sw - inset, inset)], fromY = [(0, inset), (inset, sh - 2 * inset), (sh - inset, inset)]
        let to = [(0, inset), (inset, width - 2 * inset), (width - inset, inset)], toY = [(0, inset), (inset, height - 2 * inset), (height - inset, inset)]
        for r in 0..<3 {
            for c in 0..<3 where to[c].1 > 0 && toY[r].1 > 0 {
                guard let piece = source.cropping(to: CGRect(x: from[c].0, y: fromY[r].0, width: from[c].1, height: fromY[r].1)) else { continue }
                // CGContext counts rows from the bottom.
                context.draw(piece, in: CGRect(x: to[c].0, y: height - toY[r].0 - toY[r].1, width: to[c].1, height: toY[r].1))
            }
        }
        guard let drawn = context.makeImage() else { return nil }
        let result = NSImage(size: NSSize(width: width, height: height))
        result.addRepresentation(NSBitmapImageRep(cgImage: drawn))
        return result
    }
    enum Radius {
        static let control: CGFloat = ds(2)
        static let panel: CGFloat = ds(2)
        static let shell: CGFloat = ds(4)
        static let bar: CGFloat = ds(1)
    }
    enum Metrics {
        static let canvas = CGSize(width: ds(256), height: ds(192))
        static let inset = ds(2)
        static let buttonHeight = ds(22)
        static let menuButtonHeight = ds(24)
        static let gap = ds(4)
        static let itemHeader = ds(32)
        static let itemSlot = ds(36)
        static let itemGrid = ds(116)
        static let itemFooter = ds(28)
        static let partySlot = ds(42)
        static let partyRowGap = ds(6)
        static let partyStagger = ds(9)
        /// Keeps a label clear of the 8pt nine-slice button border (`pc-button`), so `hgssFit` shrinks it inside.
        static let buttonLabelInset = ds(4)
        /// One step between the parts of a menu row: frame edge, icon, title, badges, frame edge (and the header's icon and title).
        static let menuSpacing = ds(6)
        /// FONT_SYSTEM advances 16 DS px a line in the original message windows.
        static let dialogueLine = ds(16)
        static let dialogueInset = ds(12)
        static let dialogueVerticalInset = ds(8)
        /// An HGSS item_icon OBJ (32×32, drawn centred on its sprite position) at exactly 2×.
        static let itemIcon = ds(32)
        /// The Lounge vending machine's menu window: a drink name and its price on one row (msg_0191_00209…).
        static let loungeMenuWidth = ds(120)
        /// FieldSystem_ShowMoneyBox: the window at tile (20, 2), 10x4 tiles, so its frame starts at (152, 8).
        static let moneyBox = CGRect(x: ds(152), y: ds(8), width: ds(80), height: ds(32))
        /// One 8-pixel tile of the field window frame (files/a/0/3/8 member 0) on each side of the window.
        static let fieldWindowFrame = ds(8)
        /// The badge screen's page arrow, as tall as its 18pt title.
        static let badgePageArrow = ds(9)
        /// The Elite Four page: each figure's own column beside its name, so a wide picture shrinks instead of overlapping.
        static let leagueFigureWidth = ds(22)
    }
    enum Lettering { case body, secondary }
    static func text(_ role: Lettering = .body) -> Font {
        switch role {
        case .body: .custom("Galmuri11-Regular", fixedSize: ds(11))
        case .secondary: .custom("Galmuri9-Regular", fixedSize: ds(9))
        }
    }
    static let shopBlue = Color(red: 48 / 255, green: 152 / 255, blue: 1)
    static let shopSlot = Color(red: 168 / 255, green: 200 / 255, blue: 216 / 255)
    static let medicineOrange = Color(red: 1, green: 136 / 255, blue: 56 / 255)
    static let ballGold = Color(red: 232 / 255, green: 184 / 255, blue: 32 / 255)
    /// The framed button's fill (`HGSSButtonStyle`), shared with its small form, the keycap.
    static let buttonBlue = Color(red: 0.05, green: 0.31, blue: 0.73)
    static let selection = Color(red: 1, green: 16 / 255, blue: 16 / 255)
    static let ink = Color(red: 0.20, green: 0.24, blue: 0.25)
    static let aqua = Color(red: 0.55, green: 0.86, blue: 0.87)
    static let green = Color(red: 0.00, green: 0.57, blue: 0.23)
    static let menuGreen = Color(red: 0.06, green: 0.51, blue: 0.31)
    static let darkGreen = Color(red: 0.00, green: 0.40, blue: 0.15)
    static let selectedGreen = Color(red: 0.11, green: 0.80, blue: 0.25)
    static let coral = Color(red: 0.96, green: 0.37, blue: 0.34)
    static let slate = Color(red: 0.49, green: 0.58, blue: 0.63)
    static let paper = Color(red: 0.90, green: 0.94, blue: 0.95)
    /// Navy velvet shared by the badge case and the badge award scene.
    static let badgeCase = Color(red: 0.13, green: 0.17, blue: 0.33)
    static func typeColor(_ type: String) -> Color {
        switch type {
        case "grass": Color(red: 0.29, green: 0.51, blue: 0.16)
        case "poison": Color(red: 0.56, green: 0.27, blue: 0.56)
        case "fire": Color(red: 0.71, green: 0.29, blue: 0.16)
        case "water": Color(red: 0.25, green: 0.43, blue: 0.69)
        case "electric": Color(red: 0.59, green: 0.45, blue: 0.08)
        case "ice": Color(red: 0.22, green: 0.49, blue: 0.55)
        case "fighting": Color(red: 0.63, green: 0.22, blue: 0.16)
        case "ground": Color(red: 0.59, green: 0.44, blue: 0.25)
        case "flying": Color(red: 0.45, green: 0.38, blue: 0.64)
        case "psychic": Color(red: 0.67, green: 0.24, blue: 0.43)
        case "bug": Color(red: 0.42, green: 0.47, blue: 0.13)
        case "rock": Color(red: 0.53, green: 0.45, blue: 0.22)
        case "ghost": Color(red: 0.37, green: 0.33, blue: 0.53)
        case "dragon": Color(red: 0.35, green: 0.29, blue: 0.65)
        case "dark": Color(red: 0.39, green: 0.34, blue: 0.32)
        case "steel": Color(red: 0.40, green: 0.45, blue: 0.50)
        default: Color(red: 0.47, green: 0.45, blue: 0.36)
        }
    }
    static func font(_ size: CGFloat = 16, bold: Bool = false) -> Font {
        .custom(bold ? "Galmuri11-Bold" : "Galmuri11-Regular", fixedSize: size)
    }
}

extension HGSS {
    /// How far fixed-box text may shrink before it would stop reading as the original lettering.
    enum Fit {
        static let gentle: CGFloat = 0.8
        static let standard: CGFloat = 0.7
        static let tight: CGFloat = 0.6
    }
}

extension View {
    /// Text inside a fixed DS box: wrap to at most `lines`, then shrink down to `minimumScale` instead of clipping.
    /// Use this (not raw `lineLimit`/`minimumScaleFactor`) so every screen copes with longer translations the same way.
    func hgssFit(lines: Int = 1, minimumScale: CGFloat = HGSS.Fit.standard) -> some View {
        lineLimit(lines).minimumScaleFactor(minimumScale)
    }

    func hgssMediumText(size: CGFloat, ink: Color) -> some View {
        font(HGSS.font(size))
            .foregroundStyle(ink)
            // The bundled font has no Medium face, so soften the added stroke.
            .shadow(color: ink.opacity(0.85), radius: 0, x: 0.8)
    }

    func hgssDialogue(ink: Color = HGSS.ink, compact: Bool = false) -> some View {
        hgssMediumText(size: compact ? HGSS.ds(9) : HGSS.ds(10), ink: ink)
            .multilineTextAlignment(.leading)
            .lineSpacing(HGSS.ds(2))
    }
}

private struct HGSSAssetBundleKey: EnvironmentKey {
    static let defaultValue = Bundle.main
}

private struct HGSSPixelsPerPointKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Screen pixels per design point inside the game panel (`HGSSGameShell`), 0 outside it.
    var hgssPixelsPerPoint: CGFloat {
        get { self[HGSSPixelsPerPointKey.self] }
        set { self[HGSSPixelsPerPointKey.self] = newValue }
    }

    var hgssAssetBundle: Bundle {
        get { self[HGSSAssetBundleKey.self] }
        set { self[HGSSAssetBundleKey.self] = newValue }
    }
}

struct HGSSButtonStyle: ButtonStyle {
    var selected = false
    var minimumHeight = HGSS.Metrics.buttonHeight
    /// Drawn like a disabled button but still pressable (it explains why it cannot be used); the cursor shows as a coral edge.
    var dimmed = false
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        let isEnabled = isEnabled && !dimmed
        return configuration.label
            .hgssDialogue(ink: isEnabled ? .white : HGSS.ink)
            .hgssFit()
            .padding(.horizontal, 8).padding(.vertical, 5)
            .frame(minHeight: minimumHeight)
            .contentShape(Rectangle())
            .background {
                HGSSFrame().fill(!isEnabled ? HGSS.slate : selected ? HGSS.coral : HGSS.buttonBlue)
                    .overlay(alignment: .top) { Color.white.opacity(0.2).frame(height: HGSS.ds(10)).padding(3) }
                    .clipShape(HGSSFrame())
            }
            .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
            .overlay { HGSSFrame().stroke(.white.opacity(0.65), lineWidth: 1).padding(3) }
            .overlay { if dimmed && selected { HGSSFrame().stroke(HGSS.coral, lineWidth: 4) } }
            .offset(y: configuration.isPressed ? 2 : 0)
    }
}

struct HGSSHPBar: View {
    let current: Int
    let maximum: Int
    private var color: Color {
        current * 5 <= maximum ? Color(red: 0.95, green: 0.21, blue: 0.17) :
        current * 2 <= maximum ? Color(red: 1, green: 0.77, blue: 0.05) : Color(red: 0.27, green: 0.95, blue: 0.21)
    }
    var body: some View {
        HStack(spacing: 3) {
            Text("HP").font(HGSS.font(12, bold: true)).foregroundStyle(.yellow)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Color(red: 0.13, green: 0.22, blue: 0.18)
                    Rectangle().fill(color)
                        .frame(width: floor(max(0, proxy.size.width - 4) * min(1, max(0, Double(current) / Double(max(1, maximum)))) / 2) * 2)
                        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.65)).frame(height: 2) }
                        .padding(2)
                }
            }
            .frame(height: 10)
            .clipShape(HGSSFrame(radius: HGSS.Radius.bar, insetAmount: 0))
        }
        .padding(.horizontal, 4).padding(.vertical, 2)
        .background(HGSS.ink, in: HGSSFrame(radius: HGSS.Radius.bar, insetAmount: 0))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.t("체력 {current}, 최대 {maximum}", ["current": "\(current)", "maximum": "\(maximum)"]))
    }
}

struct HGSSBallMark: View {
    var pixelScale: CGFloat = 4
    var body: some View {
        Canvas { context, size in
            let rows = ["...kkkk...", "..krrrrk..", ".krrrrrrk.", "krrrrrrrrk", "kkkkwwkkkk", "kwwwkkwwwk", "kwwwwwwwwk", ".kwwwwwwk.", "..kwwwwk..", "...kkkk..."]
            let unit = min(size.width, size.height) / 10
            for (y, row) in rows.enumerated() {
                for (x, cell) in row.enumerated() where cell != "." {
                    let color: Color = cell == "k" ? HGSS.ink : cell == "r" ? HGSS.coral : .white
                    context.fill(Path(CGRect(x: CGFloat(x) * unit, y: CGFloat(y) * unit, width: unit, height: unit)), with: .color(color))
                }
            }
        }
        .frame(width: 10 * pixelScale, height: 10 * pixelScale)
        .accessibilityHidden(true)
    }
}

struct HGSSPromptBar: View {
    let text: String
    var backSelected = false
    /// Draws ←, →, Enter and Esc in the text as pixel keycaps (the starter cases and the Red reward).
    var keycaps = false
    var buttonHeight = HGSS.Metrics.buttonHeight
    /// The Back button's label where leaving means something more specific (the Red reward's 나중에 받기).
    var backTitle = L10n.t("돌아가기")
    /// Nil draws no Back button (the main menu has nothing to go back to).
    let onBack: (() -> Void)?
    var body: some View {
        HStack(spacing: HGSS.Metrics.gap) {
            // An empty prompt (settings) draws no text box; 돌아가기 keeps its place on the right.
            if text.isEmpty {
                Spacer(minLength: 0)
            } else {
                Group {
                    if keycaps { HGSSKeyHint(text: text).hgssDialogue(compact: true) }
                    else { Text(text).hgssDialogue(compact: true).minimumScaleFactor(HGSS.Fit.standard) }
                }
                    .padding(.vertical, HGSS.Metrics.inset)
                    .frame(maxWidth: .infinity, minHeight: buttonHeight, alignment: .leading)
                    .padding(.horizontal, HGSS.Metrics.gap)
                    .background(.white, in: HGSSFrame(radius: HGSS.Radius.panel))
                    .overlay { HGSSFrame().stroke(Color(red: 0.91, green: 0.64, blue: 0.03), lineWidth: 4) }
            }
            if let onBack {
                Button(backTitle, action: onBack).buttonStyle(HGSSButtonStyle(selected: backSelected, minimumHeight: buttonHeight))
                    .accessibilityValue(backSelected ? L10n.t("선택됨") : "")
            }
        }
    }
}

struct HGSSChoiceTabs<Value: Hashable>: View {
    let values: [Value]
    @Binding var selection: Value
    let title: (Value) -> String
    var body: some View {
        HStack(spacing: 2) {
            ForEach(values, id: \.self) { value in
                Button { selection = value } label: {
                    Text(title(value)).frame(maxWidth: .infinity)
                }
                .buttonStyle(HGSSButtonStyle(selected: selection == value))
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
    }
}

extension View {
    /// Subviews register game shortcuts using isEnabled. Block pointer input separately,
    /// including plain gestures and clicks outside a smaller foreground panel.
    func panelModal<Panel: View>(isPresented: Bool, @ViewBuilder panel: () -> Panel) -> some View {
        disabled(isPresented)
            .allowsHitTesting(!isPresented)
            .accessibilityHidden(isPresented)
            .overlay { if isPresented { panel() } }
    }
}
