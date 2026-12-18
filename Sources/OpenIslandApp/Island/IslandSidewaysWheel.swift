import AppKit

/// A mouse wheel rolls up and down, and a row that scrolls sideways (the
/// tray's file row, the design kit's colors and links) takes only sideways
/// travel. On a trackpad the fingers go sideways. With a wheel mouse the row
/// never moved. A plain wheel over such a row is turned onto the row's axis,
/// the way holding Shift turns it.
enum IslandSidewaysWheel {
    /// True for a wheel with no phases that rolls up or down more than
    /// sideways. A trackpad and a Magic Mouse send phases and scroll sideways
    /// themselves. With Shift held the travel already arrives sideways.
    static func isPlainUpDown(
        phase: NSEvent.Phase,
        momentumPhase: NSEvent.Phase,
        deltaX: CGFloat,
        deltaY: CGFloat
    ) -> Bool {
        phase.isEmpty && momentumPhase.isEmpty && deltaY != 0 && abs(deltaY) > abs(deltaX)
    }

    static func isPlainUpDown(_ event: NSEvent) -> Bool {
        event.type == .scrollWheel && isPlainUpDown(
            phase: event.phase,
            momentumPhase: event.momentumPhase,
            deltaX: event.scrollingDeltaX,
            deltaY: event.scrollingDeltaY
        )
    }

    /// A wheel event with the up and down travel of `event` on the sideways
    /// axis: rolling toward the end of a page goes toward the end of the
    /// row. Nil when the event cannot be read or made.
    ///
    /// The event is made new and not copied. A wheel event from a real
    /// mouse carries the device's own record of the roll, which a copy
    /// would keep as it was, up and down. A new event holds only the
    /// numbers written here.
    static func turned(_ event: NSEvent) -> NSEvent? {
        guard let source = event.cgEvent else { return nil }
        let isContinuous = source.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        guard let made = CGEvent(
            scrollWheelEvent2Source: nil,
            units: isContinuous ? .pixel : .line,
            wheelCount: 2,
            wheel1: 0,
            wheel2: 0,
            wheel3: 0
        ) else { return nil }
        // The whole-line field goes first: writing it resets the two finer
        // fields, which are then written over it.
        made.setIntegerValueField(
            .scrollWheelEventDeltaAxis2,
            value: source.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        )
        made.setDoubleValueField(
            .scrollWheelEventFixedPtDeltaAxis2,
            value: source.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        )
        made.setIntegerValueField(
            .scrollWheelEventPointDeltaAxis2,
            value: source.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        )
        made.location = source.location
        made.flags = source.flags
        made.timestamp = source.timestamp
        return NSEvent(cgEvent: made)
    }

    /// Hands a plain wheel over a sideways row to that row, turned. Answers
    /// false for every other event, which then goes its usual way.
    /// `hit` is the view under the pointer and `windowPoint` the pointer in
    /// the window.
    @MainActor
    static func scrollRow(under hit: NSView?, windowPoint: NSPoint, with event: NSEvent) -> Bool {
        guard isPlainUpDown(event),
              let row = IslandScrollContent.sidewaysRow(from: hit, windowPoint: windowPoint),
              let turned = turned(event) else { return false }
        row.scrollWheel(with: turned)
        return true
    }
}
