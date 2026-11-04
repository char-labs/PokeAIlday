import SwiftUI

enum HGSS {
    static let ink = Color(red: 0.20, green: 0.24, blue: 0.25)
    static let aqua = Color(red: 0.55, green: 0.86, blue: 0.87)
    static let green = Color(red: 0.00, green: 0.57, blue: 0.23)
    static let darkGreen = Color(red: 0.00, green: 0.40, blue: 0.15)
    static let selectedGreen = Color(red: 0.11, green: 0.80, blue: 0.25)
    static let coral = Color(red: 0.96, green: 0.37, blue: 0.34)
    static let slate = Color(red: 0.49, green: 0.58, blue: 0.63)
    static let paper = Color(red: 0.90, green: 0.94, blue: 0.95)
    static func font(_ size: CGFloat = 16, bold: Bool = false) -> Font {
        .custom(bold ? "Galmuri11-Bold" : "Galmuri11-Regular", fixedSize: size)
    }
}

struct HGSSFrame: Shape {
    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: 1, dy: 1)
        let cut = min(6, min(r.width, r.height) / 4)
        var path = Path()
        path.move(to: CGPoint(x: r.minX + cut, y: r.minY))
        path.addLines([
            CGPoint(x: r.maxX - cut, y: r.minY), CGPoint(x: r.maxX - cut, y: r.minY + 2),
            CGPoint(x: r.maxX - 2, y: r.minY + 2), CGPoint(x: r.maxX - 2, y: r.minY + cut),
            CGPoint(x: r.maxX, y: r.minY + cut), CGPoint(x: r.maxX, y: r.maxY - cut),
            CGPoint(x: r.maxX - 2, y: r.maxY - cut), CGPoint(x: r.maxX - 2, y: r.maxY - 2),
            CGPoint(x: r.maxX - cut, y: r.maxY - 2), CGPoint(x: r.maxX - cut, y: r.maxY),
            CGPoint(x: r.minX + cut, y: r.maxY), CGPoint(x: r.minX + cut, y: r.maxY - 2),
            CGPoint(x: r.minX + 2, y: r.maxY - 2), CGPoint(x: r.minX + 2, y: r.maxY - cut),
            CGPoint(x: r.minX, y: r.maxY - cut), CGPoint(x: r.minX, y: r.minY + cut),
            CGPoint(x: r.minX + 2, y: r.minY + cut), CGPoint(x: r.minX + 2, y: r.minY + 2),
            CGPoint(x: r.minX + cut, y: r.minY + 2),
        ])
        path.closeSubpath()
        return path
    }
}

struct HGSSButtonStyle: ButtonStyle {
    var selected = false
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(HGSS.font(14))
            .padding(.horizontal, 8).padding(.vertical, 5)
            .foregroundStyle(isEnabled ? Color.white : HGSS.ink)
            .background(HGSSFrame().fill(!isEnabled ? HGSS.slate : selected ? HGSS.coral : Color(red: 0.05, green: 0.31, blue: 0.73)))
            .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
            .overlay { HGSSFrame().stroke(.white.opacity(0.65), lineWidth: 1).padding(3) }
            .offset(y: configuration.isPressed ? 2 : 0)
    }
}

struct HGSSHPBar: View {
    let current: Int
    let maximum: Int
    private var color: Color {
        current * 4 <= maximum ? Color(red: 0.95, green: 0.21, blue: 0.17) :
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
        }
        .padding(.horizontal, 4).padding(.vertical, 2)
        .background(HGSS.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("체력 \(current), 최대 \(maximum)")
    }
}

struct HGSSBallMark: View {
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
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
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
