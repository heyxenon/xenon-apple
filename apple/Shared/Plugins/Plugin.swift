import Foundation

// An entry of the "plugins" call and event: a program xenon wrote to run on
// this device. tools are the only tools it may use, and problem is why its
// last run failed.
struct Plugin: Decodable, Identifiable {
    let name: String
    let title: String
    let about: String
    let tools: [String]
    let on: Bool
    let problem: String?
    var id: String { name }
}
