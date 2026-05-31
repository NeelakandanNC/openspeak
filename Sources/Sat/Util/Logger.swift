import Foundation
import OSLog

/// Single source of truth for `os.Logger` instances. Every service owns
/// its own category so Console.app can filter cleanly.
public enum SatLog {
    public static let subsystem = "com.openspeak.sat"

    public static let app       = Logger(subsystem: subsystem, category: "app")
    public static let audio     = Logger(subsystem: subsystem, category: "audio")
    public static let wake      = Logger(subsystem: subsystem, category: "wake")
    public static let hotkey    = Logger(subsystem: subsystem, category: "hotkey")
    public static let inference = Logger(subsystem: subsystem, category: "inference")
    public static let sidecar   = Logger(subsystem: subsystem, category: "sidecar")
    public static let storage   = Logger(subsystem: subsystem, category: "storage")
    public static let ui        = Logger(subsystem: subsystem, category: "ui")
}
