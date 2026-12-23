/// The scale a scrubber draws: the chapter, track or part that holds the position, or the book.
enum ScrubScale: Equatable {
    case segment, book
}

/**
 * Arbitrates the two scrubbers over their shared position preview. One finger holds the position
 * at a time: a gesture that asks while the other scale holds is refused, and stays refused until
 * every finger lifts from its own scale. A finger parked on the other bar can therefore neither
 * take the thumb mid-drag nor seize it back the moment the first finger lets go.
 */
struct ScrubClaim {
    /// The scale whose finger holds the position, while one does.
    private(set) var holder: ScrubScale?
    private var refused: Set<ScrubScale> = []

    /// Whether a gesture on `scale` may take the position now. A refusal is remembered until
    /// `released(_:)` reports that every finger lifted from that scale.
    mutating func take(_ scale: ScrubScale) -> Bool {
        if refused.contains(scale) { return false }
        if let holder, holder != scale {
            refused.insert(scale)
            return false
        }
        holder = scale
        return true
    }

    /// Releases the position when `scale` holds it; another scale's let-go changes nothing.
    mutating func letGo(_ scale: ScrubScale) {
        if holder == scale { holder = nil }
    }

    /// Every finger lifted from `scale`; a gesture refused there may ask again.
    mutating func released(_ scale: ScrubScale) {
        refused.remove(scale)
    }

    /// Whether a tap may move the position: no finger holds it.
    var tapAllowed: Bool { holder == nil }
}
