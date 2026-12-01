import Foundation

/// The app's internal URLs, shared by widgets, Live Activities and
/// notifications so every surface opens the same destinations.
enum DeepLink: Equatable, Sendable {
    case day(Int)
    /// A day's story opened at its teaching — the midday notification.
    case deeper(Int)
    /// A day's story opened at its reflection — the evening notification.
    case reflect(Int)
    case companion
    /// A walking-companions invitation: mount://join/CODE.
    case join(String)
    /// A walking group's conversation: mount://group/ID.
    case group(String)

    static let scheme = "mount"

    var url: URL {
        switch self {
        case .day(let number): URL(string: "\(Self.scheme)://day/\(number)")!
        case .deeper(let number): URL(string: "\(Self.scheme)://day/\(number)/deeper")!
        case .reflect(let number): URL(string: "\(Self.scheme)://day/\(number)/reflect")!
        case .companion: URL(string: "\(Self.scheme)://companion")!
        case .join(let code): URL(string: "\(Self.scheme)://join/\(code)")!
        case .group(let id): URL(string: "\(Self.scheme)://group/\(id)")!
        }
    }

    init?(url: URL) {
        guard url.scheme == Self.scheme else { return nil }
        switch url.host() {
        case "companion":
            self = .companion
        case "join":
            let code = url.lastPathComponent.uppercased()
            guard code.count >= 6, code.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
            self = .join(code)
        case "group":
            let id = url.lastPathComponent
            guard id.count >= 8, id.allSatisfy({ $0.isHexDigit || $0 == "-" }) else { return nil }
            self = .group(id)
        case "day":
            // mount://day/4, mount://day/4/deeper, or mount://day/4/reflect
            let parts = url.pathComponents.filter { $0 != "/" }
            guard let first = parts.first, let number = Int(first), number >= 1 else { return nil }
            switch parts.dropFirst().first {
            case "deeper": self = .deeper(number)
            case "reflect": self = .reflect(number)
            default: self = .day(number)
            }
        default:
            return nil
        }
    }
}
