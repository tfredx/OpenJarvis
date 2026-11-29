#if DEBUG
import Foundation
import JarvisCore
import SwiftUI
import UIKit

@MainActor
struct DeviceResearchView: View {
    private struct Checkpoint: Codable {
        let corpus: String
        let operatingSystem: String
        let build: String
        let sourceCommit: String?
        var results: [String: [ResearchObservation]]
    }

    @ObservedObject var app: AppState
    @Environment(\.scenePhase) private var scenePhase
    @State private var experiment = ResearchExperiment.extract
    @State private var budget = 12
    @State private var batch = 5
    @State private var worker: Task<Void, Never>?
    @State private var pause = false
    @State private var count = 0
    @State private var status = ""
    @State private var results: [String: [ResearchObservation]] = [:]
    @State private var bootFailed = false

    private var rows: [ResearchObservation] { results[experiment.rawValue, default: []] }
    private var completed: [ResearchObservation] { rows.filter { $0.failure == nil } }
    private var precision: String {
        let tp = completed.map(\.truePositives).reduce(0, +)
        let fp = completed.map(\.falsePositives).reduce(0, +)
        return ratio(tp, tp + fp)
    }

    private var recall: String {
        let tp = completed.map(\.truePositives).reduce(0, +)
        let fn = completed.map(\.falseNegatives).reduce(0, +)
        return ratio(tp, tp + fn)
    }

    private func ratio(_ numerator: Int, _ denominator: Int) -> String {
        guard denominator > 0 else { return "—" }
        return (Double(numerator) / Double(denominator)).formatted(.percent.precision(.fractionLength(1)))
    }

    private var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
    }

    private func checkpointURL() throws -> URL {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
        var root = support.appendingPathComponent("JarvisSyntheticResearch", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
        return root.appendingPathComponent("checkpoint.json")
    }

    private var checkpoint: Checkpoint {
        Checkpoint(corpus: ResearchBenchmark.corpusID,
                   operatingSystem: ProcessInfo.processInfo.operatingSystemVersionString,
                   build: build,
                   sourceCommit: Bundle.main.object(forInfoDictionaryKey: "OpenJarvisSourceCommit") as? String,
                   results: results)
    }

    private func save() throws {
        try JSONEncoder().encode(checkpoint).write(to: checkpointURL(), options: [.atomic, .completeFileProtection])
    }

    private func restore() {
        do {
            count = try ResearchBenchmark.caseIDs().count
            let url = try checkpointURL()
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            let saved = try JSONDecoder().decode(Checkpoint.self, from: Data(contentsOf: url))
            guard saved.corpus == checkpoint.corpus, saved.operatingSystem == checkpoint.operatingSystem,
                  saved.build == checkpoint.build, saved.sourceCommit == checkpoint.sourceCommit else {
                status = "Prior results belong to a different build or OS. Clear synthetic results to start."
                bootFailed = true
                return
            }
            results = saved.results
        } catch {
            status = "Could not read the synthetic checkpoint."
            bootFailed = true
        }
    }

    private func start() {
        guard worker == nil, app.canChangeSessions, scenePhase == .active, !bootFailed else { return }
        pause = false
        let selection = experiment
        let limit = budget
        let runBatch = batch
        worker = Task { @MainActor in
            defer { worker = nil }
            await app.runResearch {
                do {
                    let ids = try ResearchBenchmark.caseIDs()
                    let done = Set(completed.map(\.query))
                    status = "Running on this iPhone"
                    var processed = 0
                    for id in ids where !done.contains(id) {
                        if pause || processed >= runBatch { break }
                        try Task.checkCancellation()
                        let row = try await ResearchBenchmark.measure(id, using: selection, budget: limit,
                                                                      infer: AppleResearch.evaluate)
                        var saved = results[selection.rawValue, default: []]
                        saved.removeAll { $0.query == id }
                        saved.append(row)
                        results[selection.rawValue] = saved
                        try save()
                        if let failure = row.failure {
                            status = "Incomplete · \(failure.rawValue)"
                            return
                        }
                        processed += 1
                    }
                    status = completed.count == ids.count ? "Complete" : "Paused · progress saved"
                } catch is CancellationError {
                    status = "Cancelled · completed cases saved"
                } catch {
                    status = "Could not complete the run or save its checkpoint."
                }
            }
        }
    }

    private var export: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let report = ExportRecord(device: UIDevice.current.model,
                                  thermalState: ProcessInfo.processInfo.thermalState.rawValue,
                                  modelAvailable: AppleResearch.isAvailable, checkpoint: checkpoint)
        return (try? encoder.encode(report)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    private struct ExportRecord: Encodable {
        let device: String
        let thermalState: Int
        let modelAvailable: Bool
        let checkpoint: Checkpoint
    }

    var body: some View {
        List {
            Section("Synthetic retrieval") {
                Picker("Experiment", selection: $experiment) {
                    ForEach(ResearchExperiment.allCases) { Text($0.rawValue).tag($0) }
                }
                Stepper("Model calls per query · \(budget)", value: $budget, in: 1...32)
                Stepper("Queries per batch · \(batch)", value: $batch, in: 1...25)
            }.disabled(worker != nil)
            Section("Run") {
                ProgressView(value: Double(completed.count), total: Double(max(count, 1))) {
                    Text("\(completed.count) of \(count) queries complete")
                }
                if worker == nil {
                    Button(completed.isEmpty ? "Start" : "Resume", action: start)
                        .disabled(!app.canChangeSessions || bootFailed || (count > 0 && completed.count == count))
                } else {
                    Button("Pause after this query") { pause = true }.disabled(pause)
                    Button("Cancel current query", role: .cancel) { worker?.cancel() }
                }
                if !status.isEmpty { Text(status).font(.footnote) }
            }
            Section("Results") {
                LabeledContent("Precision", value: precision)
                LabeledContent("Recall", value: recall)
                LabeledContent("Unanswerable-query injections", value: "\(completed.filter(\.unanswerableInjection).count)")
                LabeledContent("Relevant selections", value: "\(completed.map(\.truePositives).reduce(0, +))")
                LabeledContent("Incorrect selections", value: "\(completed.map(\.falsePositives).reduce(0, +))")
                LabeledContent("Missed relevant notes", value: "\(completed.map(\.falseNegatives).reduce(0, +))")
                LabeledContent("Model calls", value: "\(rows.map(\.modelCalls).reduce(0, +))")
                if !results.isEmpty { ShareLink(item: export) { Label("Share synthetic results", systemImage: "square.and.arrow.up") } }
                Button("Clear synthetic results", role: .destructive) {
                    do {
                        let url = try checkpointURL()
                        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
                        results = [:]
                        bootFailed = false
                        status = ""
                    } catch { status = "Could not clear the synthetic checkpoint." }
                }.disabled(worker != nil)
            }
        }
        .navigationTitle("Local research")
        .onAppear(perform: restore)
        .onDisappear { worker?.cancel() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { worker?.cancel() }
        }
    }
}
#endif
