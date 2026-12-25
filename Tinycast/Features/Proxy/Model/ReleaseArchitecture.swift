import Foundation

enum ReleaseArchitecture: Sendable {
    case appleSilicon
    case intel

    /// Resolved per slice at compile time so a universal binary picks its launched architecture.
    static var current: ReleaseArchitecture {
        #if arch(x86_64)
            .intel
        #else
            .appleSilicon
        #endif
    }
}
