//
//  UsageCollectionService.swift
//  AIUsage
//
//  Created by qiyang on 2026/3/31.
//

import Foundation

enum UsageCollectionError: LocalizedError {
    case unsupportedPlatform
    case noRecentUsage

    var errorDescription: String? {
        switch self {
        case .unsupportedPlatform:
            "Usage collection is only available on macOS. iPhone and iPad should rely on synced snapshots."
        case .noRecentUsage:
            "No recent Codex token events were found in the last 5 hours."
        }
    }
}

struct UsageCollectionService {
    private let fileManager = FileManager.default
    private let decoder = JSONDecoder()
    private let iso8601Formatter = ISO8601DateFormatter()

    func collectSnapshot() throws -> UsageSnapshot {
#if os(macOS)
        let now = Date()
        let windowStart = now.addingTimeInterval(-5 * 60 * 60)
        let recentEvents = try CodexDirectoryAccess.withAccess { codexDirectory in
            try latestSessionEvents(in: codexDirectory, since: windowStart)
        }
        guard !recentEvents.isEmpty else {
            throw UsageCollectionError.noRecentUsage
        }

        let latestEvent = recentEvents.max(by: { $0.timestamp < $1.timestamp })!

        return UsageSnapshot(
            sourceDeviceID: Self.deviceIdentifier,
            sourceDeviceName: Self.deviceName,
            capturedAt: latestEvent.timestamp,
            windowStart: windowStart,
            totalRequests: recentEvents.count,
            inputTokens: recentEvents.reduce(into: 0) { $0 += $1.totalInputTokens },
            outputTokens: recentEvents.reduce(into: 0) { $0 += $1.outputTokens },
            cacheCreationTokens: recentEvents.reduce(into: 0) { $0 += $1.reasoningOutputTokens },
            cacheReadTokens: recentEvents.reduce(into: 0) { $0 += $1.cachedInputTokens },
            syncState: .pendingUpload
        )
#else
        throw UsageCollectionError.unsupportedPlatform
#endif
    }

    private func latestSessionEvents(in codexDirectory: URL, since windowStart: Date) throws -> [SessionUsageEvent] {
        let roots = [
            codexDirectory.appending(path: "sessions"),
            codexDirectory.appending(path: "archived_sessions")
        ]

        var events: [SessionUsageEvent] = []

        for root in roots where fileManager.fileExists(atPath: root.path()) {
            let enumerator = fileManager.enumerator(
                at: root,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
            )

            while let fileURL = enumerator?.nextObject() as? URL {
                guard fileURL.pathExtension == "jsonl" else { continue }

                let resourceValues = try fileURL.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
                guard resourceValues.isRegularFile == true else { continue }

                if let modificationDate = resourceValues.contentModificationDate,
                   modificationDate < windowStart {
                    continue
                }

                if let event = try latestTokenCountEvent(in: fileURL), event.timestamp >= windowStart {
                    events.append(event)
                }
            }
        }

        return events
    }

    private func latestTokenCountEvent(in fileURL: URL) throws -> SessionUsageEvent? {
        let data = try Data(contentsOf: fileURL)
        var latestEvent: SessionUsageEvent?

        for line in data.split(separator: 0x0A) {
            guard let eventLine = try? decoder.decode(SessionEventLine.self, from: Data(line)),
                  eventLine.payload.type == "token_count",
                  let timestamp = iso8601Formatter.date(from: eventLine.timestamp) else {
                continue
            }

            latestEvent = SessionUsageEvent(
                timestamp: timestamp,
                totalInputTokens: eventLine.payload.info.totalTokenUsage.inputTokens,
                cachedInputTokens: eventLine.payload.info.totalTokenUsage.cachedInputTokens,
                outputTokens: eventLine.payload.info.totalTokenUsage.outputTokens,
                reasoningOutputTokens: eventLine.payload.info.totalTokenUsage.reasoningOutputTokens
            )
        }

        return latestEvent
    }

    static var deviceName: String {
        ProcessInfo.processInfo.hostName
    }

    static var deviceIdentifier: String {
        deviceName
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
    }
}

private struct SessionUsageEvent {
    let timestamp: Date
    let totalInputTokens: Int
    let cachedInputTokens: Int
    let outputTokens: Int
    let reasoningOutputTokens: Int
}

private struct SessionEventLine: Decodable {
    let timestamp: String
    let payload: SessionEventPayload
}

private struct SessionEventPayload: Decodable {
    let type: String
    let info: SessionTokenInfo
}

private struct SessionTokenInfo: Decodable {
    let totalTokenUsage: SessionTokenUsage

    enum CodingKeys: String, CodingKey {
        case totalTokenUsage = "total_token_usage"
    }
}

private struct SessionTokenUsage: Decodable {
    let inputTokens: Int
    let cachedInputTokens: Int
    let outputTokens: Int
    let reasoningOutputTokens: Int

    enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case cachedInputTokens = "cached_input_tokens"
        case outputTokens = "output_tokens"
        case reasoningOutputTokens = "reasoning_output_tokens"
    }
}
