//
//  ContentView.swift
//  AIUsage
//
//  Created by qiyang on 2026/3/31.
//

import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \UsageSnapshot.capturedAt, order: .reverse) private var snapshots: [UsageSnapshot]
    @State private var collector = UsageCollectionService()
    @State private var isCollecting = false
    @State private var collectorMessage: String?
    @State private var codexDirectoryPath = CodexDirectoryAccess.storedDirectoryPath

    private var latestSnapshot: UsageSnapshot? {
        snapshots.first
    }

    var body: some View {
        NavigationViewWrapper {
            List {
                if let latestSnapshot {
                    Section {
                        OverviewSection(snapshot: latestSnapshot)
                    }

                    Section("Token Breakdown") {
                        TokenBreakdownSection(snapshot: latestSnapshot)
                    }

                    Section("Sync Strategy") {
                        SyncStrategySection(snapshot: latestSnapshot)
                    }

                    Section("Collection") {
                        CollectionSection(
                            snapshot: latestSnapshot,
                            collectorMessage: collectorMessage,
                            codexDirectoryPath: codexDirectoryPath,
                            isCollecting: isCollecting,
                            chooseDirectory: chooseCodexDirectory,
                            collectNow: collectNow,
                            insertDemoSnapshot: addSampleSnapshot
                        )
                    }
                } else {
                    Section {
                        EmptyStateSection(
                            addSample: addSampleSnapshot,
                            codexDirectoryPath: codexDirectoryPath,
                            collectNow: collectNow,
                            chooseDirectory: chooseCodexDirectory,
                            isCollecting: isCollecting
                        )
                    }
                }

                Section("Recent Snapshots") {
                    if snapshots.isEmpty {
                        ContentUnavailableView(
                            "No usage snapshots yet",
                            systemImage: "chart.xyaxis.line",
                            description: Text("Start from macOS, capture a 5-hour usage window, then sync the normalized snapshot to iPhone and iPad.")
                        )
                    } else {
                        ForEach(snapshots) { snapshot in
                            SnapshotRow(snapshot: snapshot)
                        }
                        .onDelete(perform: deleteSnapshots)
                    }
                }
            }
            .navigationTitle("Codex Usage")
#if os(iOS)
            .listStyle(.insetGrouped)
#endif
            .toolbar {
#if os(iOS)
                ToolbarItem(placement: .navigationBarTrailing) {
                    EditButton()
                }
#endif
                ToolbarItem {
                    Button(action: collectNow) {
                        Label("Collect", systemImage: "arrow.down.circle")
                    }
                    .disabled(!canCollect || isCollecting || codexDirectoryPath == nil)
                }

                ToolbarItem {
                    Button(action: addSampleSnapshot) {
                        Label("Demo", systemImage: "plus")
                    }
                }
            }
        }
    }

    private var canCollect: Bool {
#if os(macOS)
        true
#else
        false
#endif
    }

    private func addSampleSnapshot() {
        withAnimation {
            let snapshot = UsageSnapshot.previewSamples().first ?? UsageSnapshot(
                sourceDeviceID: "mac-local",
                sourceDeviceName: "Local Mac",
                capturedAt: .now,
                windowStart: .now.addingTimeInterval(-5 * 60 * 60),
                totalRequests: 24,
                inputTokens: 80_000,
                outputTokens: 25_000,
                cacheCreationTokens: 12_000,
                cacheReadTokens: 34_000,
                syncState: .localOnly
            )
            modelContext.insert(snapshot)
            try? modelContext.save()
        }
    }

    private func collectNow() {
        guard !isCollecting else { return }

        isCollecting = true
        collectorMessage = nil

        Task {
            do {
                let snapshot = try collector.collectSnapshot()
                await MainActor.run {
                    withAnimation {
                        modelContext.insert(snapshot)
                        try? modelContext.save()
                        collectorMessage = "Collected on macOS and marked for CloudKit upload."
                        isCollecting = false
                    }
                }
            } catch {
                await MainActor.run {
                    collectorMessage = error.localizedDescription
                    isCollecting = false
                }
            }
        }
    }

    private func chooseCodexDirectory() {
#if os(macOS)
        do {
            if let url = try CodexDirectoryAccess.requestAccess() {
                codexDirectoryPath = url.path(percentEncoded: false)
                collectorMessage = "Granted access to \(url.lastPathComponent). The app can now read local Codex sessions."
            }
        } catch {
            collectorMessage = error.localizedDescription
        }
#endif
    }

    private func deleteSnapshots(offsets: IndexSet) {
        withAnimation {
            for index in offsets {
                modelContext.delete(snapshots[index])
            }
            try? modelContext.save()
        }
    }
}

private struct OverviewSection: View {
    let snapshot: UsageSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Latest 5-hour window")
                .font(.headline)

            HStack(alignment: .top, spacing: 12) {
                MetricCard(title: "Sessions", value: "\(snapshot.totalRequests)", symbol: "rectangle.stack.fill.badge.person.crop")
                MetricCard(title: "Total Tokens", value: snapshot.totalTokens.formatted(.number), symbol: "sum")
            }

            HStack(alignment: .top, spacing: 12) {
                MetricCard(title: "Source", value: snapshot.sourceDeviceName, symbol: "desktopcomputer")
                MetricCard(title: "Captured", value: snapshot.capturedAt.formatted(.dateTime.month().day().hour().minute()), symbol: "clock")
            }
        }
        .padding(.vertical, 4)
    }
}

private struct TokenBreakdownSection: View {
    let snapshot: UsageSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TokenRow(title: "Input", value: snapshot.inputTokens)
            TokenRow(title: "Output", value: snapshot.outputTokens)
            TokenRow(title: "Reasoning", value: snapshot.reasoningTokens)
            TokenRow(title: "Cached Input", value: snapshot.cachedInputTokens)
        }
        .padding(.vertical, 4)
    }
}

private struct SyncStrategySection: View {
    let snapshot: UsageSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(statusText, systemImage: statusSymbol)
                .font(.headline)
                .foregroundStyle(statusColor)

            Text("This architecture is feasible: let macOS be the source of truth for collection, then sync normalized usage snapshots through CloudKit to iPhone and iPad.")

            Text("Prefer syncing aggregated windows and daily summaries instead of raw Codex logs. That keeps CloudKit payloads smaller, avoids parser coupling on mobile, and makes the non-macOS clients read-only by default.")
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private var statusText: String {
        switch snapshot.syncState {
        case .localOnly:
            "Captured locally on macOS"
        case .pendingUpload:
            "Waiting for iCloud sync"
        case .synced:
            "Synced through CloudKit"
        case .failed:
            "Last sync failed"
        }
    }

    private var statusSymbol: String {
        switch snapshot.syncState {
        case .localOnly:
            "internaldrive"
        case .pendingUpload:
            "arrow.triangle.2.circlepath.icloud"
        case .synced:
            "checkmark.icloud"
        case .failed:
            "exclamationmark.icloud"
        }
    }

    private var statusColor: Color {
        switch snapshot.syncState {
        case .localOnly:
            .orange
        case .pendingUpload:
            .blue
        case .synced:
            .green
        case .failed:
            .red
        }
    }
}

private struct EmptyStateSection: View {
    let addSample: () -> Void
    let codexDirectoryPath: String?
    let collectNow: () -> Void
    let chooseDirectory: () -> Void
    let isCollecting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ContentUnavailableView(
                "Waiting for macOS collector",
                systemImage: "desktopcomputer.and.arrow.down",
                description: Text("Treat the Mac as the collector, then replicate lightweight snapshots to the other platforms through iCloud.")
            )

            HStack {
#if os(macOS)
                Button("Choose Codex Directory", action: chooseDirectory)
                    .buttonStyle(.bordered)

                Button(isCollecting ? "Collecting..." : "Collect on This Mac", action: collectNow)
                    .buttonStyle(.borderedProminent)
                    .disabled(isCollecting || codexDirectoryPath == nil)
#endif

                Button("Insert Demo Snapshot", action: addSample)
                    .buttonStyle(.bordered)
            }

            if let codexDirectoryPath {
                Text(codexDirectoryPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct CollectionSection: View {
    let snapshot: UsageSnapshot
    let collectorMessage: String?
    let codexDirectoryPath: String?
    let isCollecting: Bool
    let chooseDirectory: () -> Void
    let collectNow: () -> Void
    let insertDemoSnapshot: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
#if os(macOS)
            Text("macOS should own data collection. Choose the local Codex data directory once, then the app will reuse that permission to read session JSONL files and aggregate token usage.")
#else
            Text("This device should stay read-only for collection. Let macOS publish snapshots, then use CloudKit to sync them here.")
#endif

            if let collectorMessage {
                Text(collectorMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            HStack {
#if os(macOS)
                Button("Choose Codex Directory", action: chooseDirectory)
                    .buttonStyle(.bordered)

                Button(isCollecting ? "Collecting..." : "Collect New Snapshot", action: collectNow)
                    .buttonStyle(.borderedProminent)
                    .disabled(isCollecting || codexDirectoryPath == nil)
#endif

                Button("Insert Demo Snapshot", action: insertDemoSnapshot)
                    .buttonStyle(.bordered)
            }

            if let codexDirectoryPath {
                Text("Authorized directory: \(codexDirectoryPath)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } else {
                Text("No Codex directory authorized yet. Pick `~/.codex` to enable real collection.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text("Latest source: \(snapshot.sourceDeviceName)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

private struct SnapshotRow: View {
    let snapshot: UsageSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(snapshot.sourceDeviceName)
                    .font(.headline)

                Spacer()

                Text(snapshot.syncState.rawValue.capitalized)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            Text("\(snapshot.totalRequests) requests • \(snapshot.totalTokens.formatted(.number)) tokens")
                .font(.subheadline)

            Text("\(snapshot.windowStart.formatted(.dateTime.month().day().hour().minute())) to \(snapshot.capturedAt.formatted(.dateTime.hour().minute()))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

private struct MetricCard: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            Text(value)
                .font(.title3.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct TokenRow: View {
    let title: String
    let value: Int

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value.formatted(.number))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

fileprivate struct NavigationViewWrapper<Content: View>: View {
    let content: () -> Content

    var body: some View {
#if os(macOS)
        NavigationSplitView {
            content()
        } detail: {
            Text("Codex usage details")
                .foregroundStyle(.secondary)
        }
#else
        NavigationStack {
            content()
        }
#endif
    }
}

#Preview("Dashboard") {
    let container = try! ModelContainer(for: UsageSnapshot.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    UsageSnapshot.previewSamples().forEach { container.mainContext.insert($0) }

    return ContentView()
        .modelContainer(container)
}
