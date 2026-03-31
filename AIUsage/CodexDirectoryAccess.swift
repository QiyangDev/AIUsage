//
//  CodexDirectoryAccess.swift
//  AIUsage
//
//  Created by qiyang on 2026/3/31.
//

import Foundation

#if os(macOS)
import AppKit
#endif

enum CodexDirectoryAccessError: LocalizedError {
    case bookmarkMissing
    case bookmarkInvalid
    case accessDenied

    var errorDescription: String? {
        switch self {
        case .bookmarkMissing:
            "Choose your Codex data directory first so the app can read local session files."
        case .bookmarkInvalid:
            "The saved Codex directory permission is no longer valid. Please choose the directory again."
        case .accessDenied:
            "The app could not access the selected Codex directory."
        }
    }
}

enum CodexDirectoryAccess {
    private static let bookmarkKey = "codex.directory.bookmark"

    static var suggestedDirectoryURL: URL {
#if os(macOS)
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex")
#else
        URL(fileURLWithPath: "/")
#endif
    }

    static var storedDirectoryPath: String? {
        guard let url = try? resolvedDirectoryURL() else { return nil }
        return url.path(percentEncoded: false)
    }

    static func resolvedDirectoryURL() throws -> URL {
#if os(macOS)
        guard let bookmark = UserDefaults.standard.data(forKey: bookmarkKey) else {
            throw CodexDirectoryAccessError.bookmarkMissing
        }

        var isStale = false
        let url = try URL(
            resolvingBookmarkData: bookmark,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )

        if isStale {
            try saveBookmark(for: url)
        }

        return url
#else
        throw CodexDirectoryAccessError.bookmarkMissing
#endif
    }

    static func withAccess<T>(_ body: (URL) throws -> T) throws -> T {
#if os(macOS)
        let url = try resolvedDirectoryURL()
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        guard didAccess else {
            throw CodexDirectoryAccessError.accessDenied
        }

        return try body(url)
#else
        throw CodexDirectoryAccessError.bookmarkMissing
#endif
    }

#if os(macOS)
    @discardableResult
    static func requestAccess() throws -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Choose Codex Data Directory"
        panel.message = "Select the .codex folder so AIUsage can read local session usage."
        panel.prompt = "Grant Access"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.directoryURL = suggestedDirectoryURL.deletingLastPathComponent()
        panel.nameFieldStringValue = ".codex"

        guard panel.runModal() == .OK, let url = panel.url else {
            return nil
        }

        try saveBookmark(for: url)
        return url
    }
#endif

    private static func saveBookmark(for url: URL) throws {
#if os(macOS)
        let bookmark = try url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
#endif
    }
}
