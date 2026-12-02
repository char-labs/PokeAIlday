import AppKit
import SwiftUI

enum GameKey: Equatable {
    case up, down, left, right, confirm, cancel, back, menu, active, heal, help, previousPage, nextPage
    case number(Int), destination(Int), pocket(backwards: Bool)

    var repeats: Bool {
        switch self {
        case .up, .down, .left, .right, .previousPage, .nextPage: true
        default: false
        }
    }

    static func decode(code: UInt16, modifiers: NSEvent.ModifierFlags) -> GameKey? {
        let flags = modifiers.intersection([.command, .control, .option, .shift])
        let digits: [UInt16: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6]
        if flags == .command { return (code == 26 ? 7 : code == 28 ? 8 : code == 25 ? 9 : digits[code]).map { .destination($0 - 1) } }
        if code == 48, flags.isEmpty || flags == .shift { return .pocket(backwards: flags == .shift) }
        if code == 44, flags == .shift { return .help }
        // Shift is the Lounge's run key, held with the arrows.
        let arrows: [UInt16: GameKey] = [123: .left, 124: .right, 125: .down, 126: .up]
        if flags == .shift, let arrow = arrows[code] { return arrow }
        guard flags.isEmpty else { return nil }
        if let digit = digits[code] { return .number(digit) }
        return [123: .left, 124: .right, 125: .down, 126: .up, 36: .confirm, 76: .confirm,
                49: .confirm, 53: .cancel, 51: .back, 11: .back, 46: .menu, 0: .active,
                4: .heal, 122: .help, 33: .previousPage, 30: .nextPage, 116: .previousPage, 121: .nextPage][Int(code)]
    }
}

struct GameListNavigation {
    static func move(_ key: GameKey, index: Int, selectable: [Int]) -> Int {
        let available = Array(Set(selectable)).sorted()
        guard let first = available.first else { return index }
        if case .number(let number) = key { return available.contains(number - 1) ? number - 1 : index }
        guard let position = available.firstIndex(of: index) else { return first }
        switch key {
        case .left, .up: return available[(position + available.count - 1) % available.count]
        case .right, .down: return available[(position + 1) % available.count]
        default: return index
        }
    }
}

struct GameGridNavigation {
    static func move(_ key: GameKey, index: Int, count: Int, columns: Int = 2, selectable: [Int]? = nil) -> Int {
        guard count > 0, columns > 0 else { return 0 }
        let current = min(max(index, 0), count - 1)
        if let selectable {
            let available = selectable.filter { (0..<count).contains($0) }
            if case .number(let number) = key { return available.contains(number - 1) ? number - 1 : current }
            let row = current / columns, column = current % columns
            let candidates = available.filter { target in
                switch key {
                case .up: return target / columns < row
                case .down: return target / columns > row
                case .left: return target % columns < column
                case .right: return target % columns > column
                default: return false
                }
            }
            func score(_ target: Int) -> Int {
                let rows = abs(target / columns - row), cols = abs(target % columns - column)
                return key == .up || key == .down ? rows * 1000 + cols : cols * 1000 + rows
            }
            return candidates.sorted { score($0) == score($1) ? $0 < $1 : score($0) < score($1) }.first ?? current
        }
        switch key {
        case .left: return current % columns > 0 ? current - 1 : current
        case .right: return current % columns < columns - 1 && current + 1 < count ? current + 1 : current
        case .up: return current >= columns ? current - columns : current
        case .down: return current / columns < (count - 1) / columns ? min(current + columns, count - 1) : current
        case .number(let number): return (1...count).contains(number) ? number - 1 : current
        default: return current
        }
    }
}

/// The return button follows occupied party slots; empty artwork never receives focus.
struct GamePartyNavigation {
    static func move(_ key: GameKey, index: Int, count: Int, columns: Int = 2) -> Int {
        guard count > 0 else { return 0 }
        let current = min(max(index, 0), count)
        if case .number(let number) = key {
            return (1...count).contains(number) ? number - 1 : current
        }
        if current == count {
            switch key {
            case .up, .left: return count - 1
            case .down, .right: return 0
            default: return current
            }
        }
        switch key {
        case .left: return current > 0 ? current - 1 : count
        case .right: return current + 1
        case .up, .down:
            let next = GameGridNavigation.move(key, index: current, count: count, columns: columns)
            return next == current ? count : next
        default: return current
        }
    }
}

@MainActor
final class GameKeyboardRouter {
    static let shared = GameKeyboardRouter()
    struct Entry {
        weak var view: NSView?
        let priority: Int
        let enabled: Bool
        let handle: (GameKey) -> Bool
    }
    private var entries: [UUID: Entry] = [:]
    /// The key being routed, for a handler that tells Space from Enter.
    private(set) var keyCode: UInt16?
    func register(_ id: UUID, entry: Entry) { entries[id] = entry }
    func remove(_ id: UUID) { entries.removeValue(forKey: id) }

    static func isTextInput(_ responder: NSResponder?) -> Bool {
        responder is NSTextView || responder is NSTextField || responder is NSComboBox || responder is HGSSNamingKeyCaptureView
    }

    func route(_ event: NSEvent, in targetWindow: NSWindow? = nil) -> Bool {
        guard let window = targetWindow ?? event.window, targetWindow != nil || window.isKeyWindow,
              !Self.isTextInput(window.firstResponder),
              let key = GameKey.decode(code: event.keyCode, modifiers: event.modifierFlags) else { return false }
        let handlers = entries.values.filter { $0.view?.window === window }
        keyCode = event.keyCode
        defer { keyCode = nil }
        return dispatch(key, repeatEvent: event.isARepeat, handlers: handlers)
    }

    func dispatch(_ key: GameKey, repeatEvent: Bool, handlers: [Entry]) -> Bool {
        // Never convert a held Enter/number/menu key into repeated commands.
        if repeatEvent && !key.repeats { return true }
        for entry in handlers.sorted(by: { $0.priority > $1.priority }) where entry.enabled {
            if entry.handle(key) { return true }
        }
        return false
    }
}

extension View {
    func gameKeyboard(priority: Int = 0, handle: @escaping (GameKey) -> Bool) -> some View {
        modifier(GameKeyboardModifier(priority: priority, handle: handle))
    }
}

private struct GameKeyboardModifier: ViewModifier {
    @Environment(\.isEnabled) private var enabled
    let priority: Int
    let handle: (GameKey) -> Bool
    func body(content: Content) -> some View {
        content.background(GameKeyboardRegistration(priority: priority, enabled: enabled, handle: handle))
    }
}

private struct GameKeyboardRegistration: NSViewRepresentable {
    let priority: Int
    let enabled: Bool
    let handle: (GameKey) -> Bool
    func makeCoordinator() -> UUID { UUID() }
    func makeNSView(context: Context) -> KeyboardAnchor { KeyboardAnchor() }
    func updateNSView(_ view: KeyboardAnchor, context: Context) {
        GameKeyboardRouter.shared.register(context.coordinator, entry: .init(view: view, priority: priority, enabled: enabled, handle: handle))
    }
    static func dismantleNSView(_ view: KeyboardAnchor, coordinator: UUID) { GameKeyboardRouter.shared.remove(coordinator) }
}

private final class KeyboardAnchor: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
