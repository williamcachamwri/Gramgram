import Foundation

/// Output formats supported by `ChatHistoryExportSheet`, mirroring `tdesktop/Telegram/SourceFiles/export/output/` plus native Markdown.
public enum ChatExportFormat: String, CaseIterable, Identifiable, Sendable {
    case html
    case json
    case markdown

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .html: "HTML Page (.html)"
        case .json: "Machine-Readable JSON (.json)"
        case .markdown: "Markdown Transcript (.md)"
        }
    }

    public var subtitle: String {
        switch self {
        case .html: "Styled browser archive modeled after Telegram Desktop HTML export"
        case .json: "Structured UTF-8 JSON matching Telegram Desktop schema"
        case .markdown: "Clean plain-text Markdown transcript for notes and repositories"
        }
    }

    public var fileExtension: String {
        switch self {
        case .html: "html"
        case .json: "json"
        case .markdown: "md"
        }
    }

    public var symbolName: String {
        switch self {
        case .html: "globe"
        case .json: "curlybraces"
        case .markdown: "doc.plaintext"
        }
    }
}

/// Media and metadata filter flags mirroring `Export::MediaSettings` in `tdesktop/Telegram/SourceFiles/export/export_settings.h`.
