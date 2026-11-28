import Foundation
import JarvisCore

@main
struct ResearchCommand {
    static func main() async throws {
        #if canImport(FoundationModels) && canImport(NaturalLanguage) && canImport(Accelerate)
        if #available(macOS 26.0, *) {
            let args = Array(CommandLine.arguments.dropFirst())
            let experiments: [ResearchExperiment]
            if args.isEmpty {
                experiments = ResearchExperiment.allCases
            } else {
                experiments = try args.map { name in
                    guard let experiment = ResearchExperiment(rawValue: name) else {
                        throw ResearchFailure.invalidConfiguration
                    }
                    return experiment
                }
            }
            for experiment in experiments {
                for id in try ResearchBenchmark.caseIDs() {
                    let row = try await ResearchBenchmark.measure(id, using: experiment, budget: 12,
                                                                  infer: AppleResearch.evaluate)
                    let json = try JSONEncoder().encode(row)
                    print("\(experiment.rawValue) \(String(decoding: json, as: UTF8.self))")
                }
            }
            return
        }
        #endif
        throw ResearchFailure.unsupported
    }
}
