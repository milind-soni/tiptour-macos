import CoreGraphics

/// Matches a previously selected control across small detector geometry changes.
extension ScreenTarget {
    func matches(_ original: ScreenTarget) -> Bool {
        guard label == original.label, source == original.source else { return false }
        let current = bounds
        let previous = original.bounds
        guard !current.isEmpty, !previous.isEmpty else { return false }
        let intersection = current.intersection(previous)
        guard !intersection.isNull else { return false }
        let intersectionArea = intersection.width * intersection.height
        let unionArea = current.width * current.height + previous.width * previous.height - intersectionArea
        return intersectionArea / unionArea >= 0.6
    }
}
