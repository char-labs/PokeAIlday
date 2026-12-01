import AppKit
import PetDomain
import SwiftUI

/// HGSS nickname entry (spec 2026-11-16-pokemon-nickname), composed from the original naming-screen layers at
/// their DS coordinates (`naming_screen.c`): bottom screen = frame, keyboard board, panel sprites, entry slots and
/// cursor; top screen (two-screen layout) = black backdrop with the prompt message box.
/// Mouse hover moves the cursor, clicks press keys, and physical typing presses the matching on-screen key.
struct HGSSNamingScreen<Icon: View>: View {
    let prompt: String
    let gender: PokemonGender
    let dualScreen: Bool
    let onCommit: (String) -> Void
    let onCancel: () -> Void
    @ViewBuilder let icon: () -> Icon

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hgssAssetBundle) private var bundle
    @StateObject private var inputSource = HGSSInputSourceMonitor()
    @State private var composer: HangulComposer
    @State private var page: HGSSNamingKeyboard.Page = HGSSInputSourceMonitor.currentSourceIsKorean() ? .hangul : .latin
    @State private var cursor = HGSSNamingCursor()
    @State private var opened = Date()
    @State private var cursorMoved = Date()
    @State private var keyPressed: Date?
    @State private var pageSwitch: (from: HGSSNamingKeyboard.Page, at: Date)?
    @State private var buttonPressed: (key: HGSSNamingKeyboard.Key, at: Date)?
    @State private var finishing: Date?

    init(prompt: String, initialText: String, gender: PokemonGender, dualScreen: Bool,
         limit: Int = PokemonNickname.maximumLength, iconBobPeriod: Int? = nil,
         onCommit: @escaping (String) -> Void, onCancel: @escaping () -> Void, @ViewBuilder icon: @escaping () -> Icon) {
        self.prompt = prompt
        self.gender = gender
        self.dualScreen = dualScreen
        self.onCommit = onCommit
        self.onCancel = onCancel
        self.icon = icon
        maximumLength = limit
        self.iconBobPeriod = iconBobPeriod
        _composer = State(initialValue: HangulComposer(text: initialText, limit: limit))
    }

    private var artwork: HGSSNamingArtwork { .shared(in: bundle) }
    /// 10 for a Pokémon nickname, 7 for the trainer's name.
    private let maximumLength: Int
    /// Nil hops like a Pokémon icon (3 of every 23 DS frames up). A period makes the picture drift up and down
    /// over that many frames instead.
    private let iconBobPeriod: Int?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion && finishing == nil)) { context in
            VStack(spacing: 0) {
                if dualScreen { topScreen(context.date) }
                bottomScreen(context.date)
            }
        }
        .frame(width: HGSS.ds(256), height: HGSS.ds(dualScreen ? 384 : 192))
        .background(Color.black)
        .background(HGSSNamingKeyCapture(onKey: handle))
        .onChange(of: inputSource.isKorean) { _, korean in switchPage(to: korean ? .hangul : .latin) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(prompt)
    }

    private func iconOffset(_ tick: Int) -> CGFloat {
        guard let period = iconBobPeriod else { return tick % 23 >= 20 ? 2 : 8 }
        // Half DS pixels (one screen point) between 5 and 8, eased by a cosine.
        return 8 - (3 * (1 - cos(2 * .pi * Double(tick % period) / Double(period)))).rounded() / 2
    }

    // MARK: Timing (DS frames, 60 per second)

    private func ticks(since date: Date?, _ now: Date) -> Int {
        guard let date else { return .max }
        return max(0, Int(now.timeIntervalSince(date) * 60))
    }

    private func animated(_ tick: Int) -> Int { reduceMotion ? 0 : tick }

    /// `NamingScreen_PaletteGlowEffect`: OBJ colour RGB(29, 15 + 10·sin θ, 0), θ from 180° in 20° steps.
    private func glow(_ now: Date) -> Color {
        let angle = reduceMotion ? 180 : (180 + 20 * ticks(since: cursorMoved, now)) % 380
        let green = 15 + Int(sin(Double(angle) * .pi / 180) * 10)
        return Color(red: 29 / 31, green: Double(green) / 31, blue: 0)
    }

    // MARK: Screens

    private func topScreen(_ now: Date) -> some View {
        ZStack(alignment: .topLeading) {
            pixels("naming-top", at: .zero).hgssSymmetricDialogueArtwork()
            // Window 9 at tiles (2, 19), FONT_MESSAGE in font palette 8.
            HGSSDialogueText(text: prompt, ink: artwork.textColor("messageForeground") ?? HGSS.ink)
                .hgssDialogueArea().frame(width: HGSS.ds(224))
                .offset(x: HGSS.ds(16), y: HGSS.ds(152))
            fade(now)
        }
        .frame(width: HGSS.ds(256), height: HGSS.ds(192), alignment: .topLeading)
        .clipped()
        .accessibilityHidden(true)
    }

    private func bottomScreen(_ now: Date) -> some View {
        let switchTick = pageSwitch.map { animated(ticks(since: $0.at, now)) }
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                pixels("naming-frame", at: .zero)
                boards(switchTick)
                panel(now, wiggle: wiggle(switchTick))
            }
            .accessibilityHidden(true)
            entry(now)
            cursorSprite(now).accessibilityHidden(true)
            controls
            fade(now).accessibilityHidden(true)
        }
        .frame(width: HGSS.ds(256), height: HGSS.ds(192), alignment: .topLeading)
        .clipped()
    }

    /// The incoming board scrolls from x 238 by -24 per frame and snaps to -11; the outgoing one drops by 10 per
    /// frame to y 196. GX window 0 hides both above y 64.
    @ViewBuilder private func boards(_ tick: Int?) -> some View {
        ZStack(alignment: .topLeading) {
            if let tick, let from = pageSwitch?.from, tick < 13 {
                board(from).offset(x: HGSS.ds(11), y: HGSS.ds(80 + CGFloat(min(10 * max(tick - 1, 0), 116))))
                let scroll = tick <= 1 ? 238 : 238 - 24 * (tick - 1)
                board(page).offset(x: HGSS.ds(scroll < -1 ? 11 : CGFloat(-scroll)), y: HGSS.ds(80))
            } else {
                board(page).offset(x: HGSS.ds(11), y: HGSS.ds(80))
            }
        }
        .frame(width: HGSS.ds(256), height: HGSS.ds(192), alignment: .topLeading)
        .mask(alignment: .bottom) { Rectangle().frame(height: HGSS.ds(192 - 64)) }
    }

    /// Board screen (namein 6..8) with the 13 × 5 characters printed at 16 × 19 cells from window (16, 8).
    private func board(_ page: HGSSNamingKeyboard.Page) -> some View {
        ZStack(alignment: .topLeading) {
            pixels("naming-board-\(page.board)", at: .zero)
            ForEach(Self.cells(page), id: \.index) { cell in
                character(cell.character, scheme: .keyboard, cell: 16)
                    .offset(x: HGSS.ds(CGFloat(16 + cell.column * 16)), y: HGSS.ds(CGFloat(12 + cell.row * 19)))
            }
        }
        .frame(width: HGSS.ds(256), height: HGSS.ds(112), alignment: .topLeading)
    }

    private struct Cell { let index: Int; let row: Int; let column: Int; let character: Character }

    private static func cells(_ page: HGSSNamingKeyboard.Page) -> [Cell] {
        HGSSNamingKeyboard.characters(page).enumerated().flatMap { row, line in
            Array(line).enumerated().compactMap { column, character in
                character == " " ? nil : Cell(index: row * 13 + column, row: row, column: column, character: character)
            }
        }
    }

    /// `SysTask_NamingScreen_WiggleEffect`: the panel shifts +4, -3, +2, 0 px on alternate frames once the board lands.
    private func wiggle(_ tick: Int?) -> CGFloat {
        guard let tick, !reduceMotion else { return 0 }
        switch tick - 11 {
        case 0...1: return 4
        case 2...3: return -3
        case 4...5: return 2
        default: return 0
        }
    }

    /// Panel (sprite 7 at 22, 56) and its children: tabs at +4/+36/+68, DEL at +136, END at +176 (y 68).
    private func panel(_ now: Date, wiggle: CGFloat) -> some View {
        let x = 22 + wiggle
        return ZStack(alignment: .topLeading) {
            sprite("panel", at: CGPoint(x: x, y: 56), tick: 0, now: now)
            ForEach(HGSSNamingKeyboard.Page.allCases, id: \.self) { tab in
                sprite("tab-\(tab.tab)-\(tab == page ? "on" : "off")", at: CGPoint(x: x + 4 + CGFloat(tab.rawValue * 32), y: 68), tick: 0, now: now)
            }
            button(.back, "del", at: CGPoint(x: x + 136, y: 68), now: now)
            button(.ok, "end", at: CGPoint(x: x + 176, y: 68), now: now)
        }
    }

    @ViewBuilder private func button(_ key: HGSSNamingKeyboard.Key, _ name: String, at point: CGPoint, now: Date) -> some View {
        let tick = buttonPressed?.key == key ? ticks(since: buttonPressed?.at, now) : .max
        if tick < 68, !reduceMotion {
            sprite("\(name)-press", at: point, tick: tick, now: now)
        } else {
            sprite(name, at: point, tick: 0, now: now)
        }
    }

    /// Entry window 3 at (80, 24), 12 px per character; slots at (80 + 12i, 39); gender at (13·max + 80, 27);
    /// the icon at (24, 8) hops 6 px for 3 of every 23 frames.
    private func entry(_ now: Date) -> some View {
        let characters = Array(composer.text)
        let tick = animated(ticks(since: opened, now))
        return ZStack(alignment: .topLeading) {
            ForEach(Array(characters.enumerated()), id: \.offset) { index, character in
                self.character(character, scheme: .entry, cell: 12)
                    .offset(x: HGSS.ds(80 + CGFloat(index * 12)), y: HGSS.ds(24))
            }
            ForEach(0..<maximumLength, id: \.self) { index in
                sprite(index == composer.count ? "entry-slot-current" : "entry-slot",
                       at: CGPoint(x: 80 + index * 12, y: 39), tick: tick, now: now)
            }
            if gender != .genderless {
                sprite(gender == .male ? "gender-male" : "gender-female",
                       at: CGPoint(x: 13 * maximumLength + 80, y: 27), tick: 0, now: now)
            }
            icon()
                .frame(width: HGSS.ds(32), height: HGSS.ds(32))
                .offset(x: HGSS.ds(24), y: HGSS.ds(iconOffset(tick)))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(composer.text.isEmpty ? L10n.t("입력 없음") : composer.text)
        .accessibilityValue(L10n.t("{count}/{limit}글자", ["count": "\(composer.count)", "limit": "\(maximumLength)"]))
    }

    /// Sprite 8: the glowing cursor, or the press burst (sequence 60) blended at 50 % for its 18 frames.
    @ViewBuilder private func cursorSprite(_ now: Date) -> some View {
        let pressTick = ticks(since: keyPressed, now)
        let position = cursor.spritePosition
        if pressTick < 18, !reduceMotion {
            sprite("press", at: position, tick: pressTick, now: now).opacity(0.5)
        } else {
            sprite(cursor.sequence, at: position, tick: animated(ticks(since: cursorMoved, now)), now: now)
        }
    }

    @ViewBuilder private func fade(_ now: Date) -> some View {
        if finishing != nil {
            Color.black.opacity(min(1, Double(ticks(since: finishing, now)) / 16))
                .frame(width: HGSS.ds(256), height: HGSS.ds(192))
                .allowsHitTesting(false)
        }
    }

    // MARK: Drawing helpers

    private func pixels(_ name: String, at point: CGPoint) -> some View {
        Group {
            if let image = artwork.image(name) {
                Image(nsImage: image).resizable().interpolation(.none)
                    .frame(width: HGSS.ds(image.size.width), height: HGSS.ds(image.size.height))
            }
        }
        .offset(x: HGSS.ds(point.x), y: HGSS.ds(point.y))
    }

    @ViewBuilder private func sprite(_ name: String, at point: CGPoint, tick: Int, now: Date) -> some View {
        if let frame = artwork.sequence(name)?.frame(at: tick), !frame.empty, let image = artwork.image(frame.image) {
            ZStack(alignment: .topLeading) {
                Image(nsImage: image).resizable().interpolation(.none)
                if frame.glow, let mask = artwork.image(frame.image + "-glow") {
                    Image(nsImage: mask).renderingMode(.template).resizable().interpolation(.none).foregroundStyle(glow(now))
                }
            }
            .frame(width: HGSS.ds(image.size.width), height: HGSS.ds(image.size.height))
            .offset(x: HGSS.ds(point.x + CGFloat(frame.x)), y: HGSS.ds(point.y + CGFloat(frame.y)))
        }
    }

    /// The original system-font glyph, centred in its cell like `NamingScreen_BlitRawCharactersToWindow`;
    /// Hangul (absent from the US font) uses Galmuri in the same colours with the same 1 px shadow.
    @ViewBuilder private func character(_ character: Character, scheme: HGSSNamingArtwork.Scheme, cell: Int) -> some View {
        if let glyph = artwork.glyph(character, scheme: scheme) {
            Image(nsImage: glyph.image).resizable().interpolation(.none)
                .frame(width: HGSS.ds(16), height: HGSS.ds(16))
                .offset(x: HGSS.ds(CGFloat((cell - glyph.width) / 2)))
        } else {
            shadowedText(String(character), foreground: artwork.textColor("\(scheme.rawValue)Foreground") ?? HGSS.ink,
                         shadow: artwork.textColor("\(scheme.rawValue)Shadow") ?? .gray)
                .frame(width: HGSS.ds(CGFloat(cell)), height: HGSS.ds(16))
        }
    }

    private func shadowedText(_ text: String, foreground: Color, shadow: Color) -> some View {
        let font = HGSS.text(.body)
        return ZStack(alignment: .topLeading) {
            Text(text).font(font).foregroundStyle(shadow).offset(x: HGSS.ds(1))
            Text(text).font(font).foregroundStyle(shadow).offset(y: HGSS.ds(1))
            Text(text).font(font).foregroundStyle(shadow).offset(x: HGSS.ds(1), y: HGSS.ds(1))
            Text(text).font(font).foregroundStyle(foreground)
        }
        .fixedSize()
    }

    // MARK: Mouse and accessibility: transparent buttons over the home row and key cells

    private var controls: some View {
        ZStack(alignment: .topLeading) {
            ForEach(HGSSNamingKeyboard.Page.allCases, id: \.self) { tab in
                control(HGSSNamingCursor(x: tab.rawValue * 2, y: 0), CGRect(x: 26 + tab.rawValue * 32, y: 60, width: 30, height: 22))
            }
            control(HGSSNamingCursor(x: 8, y: 0), CGRect(x: 158, y: 60, width: 37, height: 22))
            control(HGSSNamingCursor(x: 11, y: 0), CGRect(x: 198, y: 60, width: 37, height: 22))
            ForEach(1..<HGSSNamingKeyboard.rows, id: \.self) { row in
                ForEach(0..<HGSSNamingKeyboard.columns, id: \.self) { column in
                    control(HGSSNamingCursor(x: column, y: row),
                            CGRect(x: 27 + column * 16, y: 88 + (row - 1) * 19, width: 16, height: 19))
                }
            }
        }
    }

    private func control(_ target: HGSSNamingCursor, _ frame: CGRect) -> some View {
        Button { moveCursor(to: target); press(typed: false) } label: {
            Color.clear.frame(width: HGSS.ds(frame.width), height: HGSS.ds(frame.height)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { moveCursor(to: target) } }
        .offset(x: HGSS.ds(frame.minX), y: HGSS.ds(frame.minY))
        .accessibilityLabel(accessibilityLabel(target.key(on: page)))
        .accessibilityAddTraits(cursor.x == target.x && cursor.y == target.y ? .isSelected : [])
    }

    private func accessibilityLabel(_ key: HGSSNamingKeyboard.Key) -> String {
        switch key {
        case .character(let character): String(character)
        case .space: L10n.t("띄어쓰기")
        case .page(let page): page.title
        case .back: L10n.t("지우기")
        case .ok: L10n.t("결정")
        case .skip: ""
        }
    }

    // MARK: Input

    private func moveCursor(to target: HGSSNamingCursor) {
        let sameButton = target.y == 0 && cursor.y == 0 && target.key(on: page) == cursor.key(on: page)
        guard !(target.x == cursor.x && target.y == cursor.y), !sameButton else { return }
        cursor = HGSSNamingCursor(x: target.x, y: target.y, previousY: cursor.y, deltaX: cursor.deltaX)
        cursorMoved = Date()
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard finishing == nil else { return true }
        guard let input = HGSSNamingInput.decode(keyCode: event.keyCode, characters: event.characters,
                                                 modifiers: event.modifierFlags,
                                                 koreanLayout: inputSource.refresh()) else { return false }
        if event.isARepeat, case .ok = input { return true }
        switch input {
        case .move(let direction):
            cursor = cursor.moved(direction, on: page)
            cursorMoved = Date()
        case .press: press(typed: false)
        case .ok:
            moveCursor(to: .ok)
            press(typed: false)
        case .delete:
            buttonPressed = (.back, Date())
            composer.deleteBackward()
        case .cancel: onCancel()
        case .page(let forward):
            let pages = HGSSNamingKeyboard.Page.allCases
            switchPage(to: pages[(page.rawValue + (forward ? 1 : pages.count - 1)) % pages.count])
        case .character(let character):
            if character == " " { _ = composer.input(" "); return true }
            guard let found = HGSSNamingKeyboard.locate(character, preferring: page) else { return true }
            switchPage(to: found.page)
            moveCursor(to: HGSSNamingCursor(x: found.x, y: found.y))
            press(typed: true)
        }
        return true
    }

    private func switchPage(to next: HGSSNamingKeyboard.Page) {
        guard next != page else { return }
        if !reduceMotion { pageSwitch = (page, Date()) }
        page = next
    }

    private func press(typed: Bool) {
        switch cursor.key(on: page) {
        case .character(let character):
            guard composer.input(character) else { return }
            keyPressed = Date()
            // HGSS moves the cursor to OK once the entry is full and the burst has played; typing keeps its place.
            if !typed, composer.count >= maximumLength { jumpToOK(after: keyPressed) }
        case .space:
            guard composer.input(" ") else { return }
            keyPressed = Date()
        case .page(let next): switchPage(to: next)
        case .back:
            buttonPressed = (.back, Date())
            composer.deleteBackward()
        case .ok: finish()
        case .skip: break
        }
    }

    private func jumpToOK(after pressed: Date?) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 300))
            if keyPressed == pressed, composer.count >= maximumLength { moveCursor(to: .ok) }
        }
    }

    /// OK: END press animation and a 16-frame brightness fade to black, then the name is kept.
    private func finish() {
        buttonPressed = (.ok, Date())
        var final = composer
        final.commit()
        let text = final.text
        guard !reduceMotion else { onCommit(text); return }
        finishing = Date()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(16 * 1000 / 60))
            onCommit(text)
            finishing = nil
        }
    }
}

/// Takes key focus while the naming screen is shown. The game keyboard router treats it as text input,
/// so game shortcuts and Esc-to-close do not run while typing a name.
final class HGSSNamingKeyCaptureView: NSView {
    var onKey: ((NSEvent) -> Bool)?
    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        claimFocus()
    }

    func claimFocus() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window, window.firstResponder !== self else { return }
            window.makeFirstResponder(self)
        }
    }

    override func keyDown(with event: NSEvent) {
        if onKey?(event) != true { super.keyDown(with: event) }
    }
}

private struct HGSSNamingKeyCapture: NSViewRepresentable {
    let onKey: (NSEvent) -> Bool
    func makeNSView(context: Context) -> HGSSNamingKeyCaptureView { HGSSNamingKeyCaptureView() }
    func updateNSView(_ view: HGSSNamingKeyCaptureView, context: Context) {
        view.onKey = onKey
        view.claimFocus()
    }
}
