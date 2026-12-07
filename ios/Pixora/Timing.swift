import os

/// Marks for the Points of Interest track in Instruments, so moving from Library to Similar
/// photos to Compare, and loading photos, can be timed on the owner's iPhone with a Release
/// build. They stay on the device and record no photo or name.
enum Timing {
    static let signposter = OSSignposter(subsystem: "com.pixoraapp.pixora", category: .pointsOfInterest)

    /// A moment, such as a tap that opens a screen or the screen appearing.
    static func mark(_ name: StaticString) { signposter.emitEvent(name) }

    /// The span of some work, such as reading one preview from Photos.
    static func measure<Value>(_ name: StaticString, _ work: () async -> Value) async -> Value {
        let state = signposter.beginInterval(name)
        defer { signposter.endInterval(name, state) }
        return await work()
    }
}
