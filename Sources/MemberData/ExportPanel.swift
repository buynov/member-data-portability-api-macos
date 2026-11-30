import AppKit
import UniformTypeIdentifiers

public enum ExportFormat: String, CaseIterable, Identifiable {
    case markdown
    case json
    case yaml

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .markdown: "Markdown"
        case .json: "JSON"
        case .yaml: "YAML"
        }
    }

    public var fileExtension: String {
        switch self {
        case .markdown: "md"
        case .json: "json"
        case .yaml: "yaml"
        }
    }

    public var contentType: UTType {
        switch self {
        case .json:
            .json
        case .markdown:
            UTType("net.daringfireball.markdown")
                ?? UTType(filenameExtension: "md")
                ?? .plainText
        case .yaml:
            UTType("public.yaml")
                ?? UTType(filenameExtension: "yaml")
                ?? .plainText
        }
    }

    public func accepts(_ pathExtension: String) -> Bool {
        switch (self, pathExtension.lowercased()) {
        case (.json, "json"), (.yaml, "yaml"), (.yaml, "yml"), (.markdown, "md"), (.markdown, "markdown"):
            true
        default:
            false
        }
    }
}

enum ExportWriteResult {
    case saved(URL)
    case cancelled
    case failed(String)
}

@MainActor
enum ExportPanel {
    static func write(text: String, format: ExportFormat) -> ExportWriteResult {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.allowsOtherFileTypes = false
        panel.title = "Export member data"
        panel.prompt = "Export"
        panel.nameFieldStringValue = suggestedFilename(format)
        panel.allowedContentTypes = [format.contentType]
        panel.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first

        guard panel.runModal() == .OK, var url = panel.url else {
            return .cancelled
        }
        if !format.accepts(url.pathExtension) {
            url = url.deletingPathExtension().appendingPathExtension(format.fileExtension)
        }
        let output = text

        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        do {
            try output.write(to: url, atomically: true, encoding: .utf8)
            return .saved(url)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private static func suggestedFilename(_ format: ExportFormat) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        let year = parts.year ?? 0
        let month = parts.month ?? 0
        let day = parts.day ?? 0
        return String(format: "linkedin-member-data-%04d-%02d-%02d.%@", year, month, day, format.fileExtension)
    }
}
