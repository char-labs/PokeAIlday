import CoreGraphics

public struct PetDragTracker {
    private var previousTranslation = CGSize.zero

    public init() {}

    public mutating func delta(for translation: CGSize) -> CGSize {
        let delta = CGSize(
            width: translation.width - previousTranslation.width,
            height: translation.height - previousTranslation.height
        )
        previousTranslation = translation
        return delta
    }

    public mutating func reset() {
        previousTranslation = .zero
    }
}
