import Foundation

public enum Command: Hashable {
    case capture(CaptureMode), open, settings, updates, quit

    public var title: String {
        switch self {
        case .capture(let mode): return mode.rawValue
        case .open: return "Open Image"
        case .settings: return "Settings"
        case .updates: return "Check for Updates"
        case .quit: return "Quit Snapquill"
        }
    }

    public static func matching(_ query: String) -> [Self] {
        let captures = CaptureMode.allCases.map(Self.capture)
        let terms = query.lowercased().split(whereSeparator: \.isWhitespace)
        if terms.isEmpty { return captures }
        let actions = captures + [.open, .settings, .updates, .quit]
        let direct = actions.filter { command in
            terms.allSatisfy { command.title.lowercased().contains($0) }
        }
        let related = actions.filter { command in
            guard !direct.contains(command) else { return false }
            let aliases: String
            switch command {
            case .settings: aliases = "preferences shortcuts appearance"
            case .open: aliases = "edit annotate"
            case .updates: aliases = "version download"
            case .capture(.record): aliases = "video gif mp4 recording movie"
            case .capture(.text): aliases = "ocr recognize"
            case .capture(.area): aliases = "region selection"
            case .capture(.screen): aliases = "display fullscreen"
            default: aliases = ""
            }
            let search = command.title.lowercased() + " " + aliases
            return terms.allSatisfy { search.contains($0) }
        }
        return direct + related
    }
}
