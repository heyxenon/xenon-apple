import SwiftUI

// xenon's copyright and licence, links to the licence and to this release's
// source, and the third-party notices, from the NOTICES.txt core/common/generate
// puts in the app's resources.
struct LicencesPage: View {
    private let notices =
        Bundle.main.url(forResource: "NOTICES", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Words.General.copyright)
                    Text(Words.General.noWarranty)
                        .font(.look(.caption))
                        .foregroundStyle(Look.quiet)
                }
                Link(Words.General.agpl, destination: URL(string: "https://www.gnu.org/licenses/agpl-3.0.html")!)
                if let source {
                    Link(Words.General.source, destination: source)
                }
            }
            // A paragraph a row, so the long notices load as they scroll in.
            Section {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph)
                        .font(.look(.caption))
                        .textSelection(.enabled)
                }
            }
        }
        .formStyle(.grouped)
        .readableWidth()
        .navigationTitle(Words.General.licences)
    }

    // The link on NOTICES.txt's Source line.
    private var source: URL? {
        notices.split(separator: "\n").first { $0.hasPrefix("Source: ") }.flatMap { URL(string: String($0.dropFirst("Source: ".count))) }
    }

    private var paragraphs: [String] {
        notices.components(separatedBy: "\n\n").filter { !$0.isEmpty }
    }
}
