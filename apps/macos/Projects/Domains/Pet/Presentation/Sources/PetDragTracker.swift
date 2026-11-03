import CoreGraphics

public struct PetDragTracker {
    private var previousPointerLocation: CGSize?

    public init() {}

    public mutating func delta(for globalPointerLocation: CGSize) -> CGSize {
        defer { previousPointerLocation = globalPointerLocation }

        guard let previousPointerLocation else { return .zero }
        return CGSize(
            width: globalPointerLocation.width - previousPointerLocation.width,
            height: globalPointerLocation.height - previousPointerLocation.height
        )
    }

    public mutating func reset() {
        previousPointerLocation = nil
    }
}
