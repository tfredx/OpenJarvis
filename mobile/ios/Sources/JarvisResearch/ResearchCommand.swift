import Foundation
import JarvisCore

@main
struct ResearchCommand {
    static func main() async throws {
        #if canImport(FoundationModels) && canImport(NaturalLanguage) && canImport(Accelerate)
        if #available(macOS 26.0, *) {
            let args = Array(CommandLine.arguments.dropFirst())
            let experiments = args.isEmpty ? ResearchExperiment.allCases : try args.map {
                guard let experiment = ResearchExperiment(rawValue: $0) else { throw ResearchFailure.invalidConfiguration }
                return experiment
            }
            for experiment in experiments {
                for id in try ResearchBenchmark.caseIDs() {
                    let row = try await ResearchBenchmark.measure(id, using: experiment, budget: 12,
                                                                  infer: AppleResearch.evaluate)
                    print("\(experiment.rawValue) \(String(decoding: try JSONEncoder().encode(row), as: UTF8.self))")
                }
            }
            return
        }
        #endif
        throw ResearchFailure.unsupported
    }
}
