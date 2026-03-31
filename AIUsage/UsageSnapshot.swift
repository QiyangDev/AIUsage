//
//  UsageSnapshot.swift
//  AIUsage
//
//  Created by qiyang on 2026/3/31.
//

import Foundation
import SwiftData

enum UsageSyncState: String, CaseIterable, Codable {
    case localOnly
    case pendingUpload
    case synced
    case failed
}

@Model
final class UsageSnapshot {
    var id: UUID = Foundation.UUID()
    var sourceDeviceID: String = ""
    var sourceDeviceName: String = ""
    var capturedAt: Date = Foundation.Date()
    var windowStart: Date = Foundation.Date()
    var windowHours: Int = 5
    var totalRequests: Int = 0
    var inputTokens: Int = 0
    var outputTokens: Int = 0
    var cacheCreationTokens: Int = 0
    var cacheReadTokens: Int = 0
    private var syncStateRawValue: String = UsageSyncState.localOnly.rawValue

    init(
        id: UUID = UUID(),
        sourceDeviceID: String,
        sourceDeviceName: String,
        capturedAt: Date,
        windowStart: Date,
        windowHours: Int = 5,
        totalRequests: Int,
        inputTokens: Int,
        outputTokens: Int,
        cacheCreationTokens: Int,
        cacheReadTokens: Int,
        syncState: UsageSyncState
    ) {
        self.id = id
        self.sourceDeviceID = sourceDeviceID
        self.sourceDeviceName = sourceDeviceName
        self.capturedAt = capturedAt
        self.windowStart = windowStart
        self.windowHours = windowHours
        self.totalRequests = totalRequests
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheCreationTokens = cacheCreationTokens
        self.cacheReadTokens = cacheReadTokens
        self.syncStateRawValue = syncState.rawValue
    }

    var syncState: UsageSyncState {
        get { UsageSyncState(rawValue: syncStateRawValue) ?? .localOnly }
        set { syncStateRawValue = newValue.rawValue }
    }

    var totalTokens: Int {
        inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens
    }

    var reasoningTokens: Int {
        cacheCreationTokens
    }

    var cachedInputTokens: Int {
        cacheReadTokens
    }
}

extension UsageSnapshot {
    static func previewSamples(now: Date = .now) -> [UsageSnapshot] {
        [
            UsageSnapshot(
                sourceDeviceID: "mac-studio",
                sourceDeviceName: "Qiyang's Mac",
                capturedAt: now,
                windowStart: now.addingTimeInterval(-5 * 60 * 60),
                totalRequests: 38,
                inputTokens: 184_000,
                outputTokens: 62_000,
                cacheCreationTokens: 21_000,
                cacheReadTokens: 96_000,
                syncState: .synced
            ),
            UsageSnapshot(
                sourceDeviceID: "mac-studio",
                sourceDeviceName: "Qiyang's Mac",
                capturedAt: now.addingTimeInterval(-90 * 60),
                windowStart: now.addingTimeInterval(-6.5 * 60 * 60),
                totalRequests: 31,
                inputTokens: 142_000,
                outputTokens: 54_000,
                cacheCreationTokens: 12_000,
                cacheReadTokens: 75_000,
                syncState: .pendingUpload
            )
        ]
    }
}
