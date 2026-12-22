import Foundation
import Testing
@testable import Hark

@Suite struct BugReportTests {
    private let report = BugReport(version: "1.0 (2+a)", system: "27.3.0 (X)", model: "Mac15,3",
                                   microphone: "on, allowed", macSound: "off")

    private func query(_ url: URL) throws -> [String: String] {
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    @Test func emailOpensADraftWithTheDetails() throws {
        let url = report.emailURL
        #expect(url.absoluteString.hasPrefix("mailto:chanin.lor@gmail.com?"))
        #expect(url.absoluteString.contains("2%2Ba"))
        #expect(try query(url)["subject"] == "Hark 1.0 (2+a): bug report")
        #expect(try query(url)["body"]?.hasSuffix(report.summary) == true)
    }

    @Test func issueFillsTheDetailsField() throws {
        let url = report.issueURL
        #expect(url.absoluteString.hasPrefix("https://github.com/chaninlaw/Hark/issues/new?"))
        #expect(url.absoluteString.contains("2%2Ba"))
        #expect(try query(url)["details"] == report.summary)
    }

    @Test func detailsNameNoDevice() {
        var preferences = Preferences()
        preferences.microphoneUID = "Mali’s AirPods"
        let live = BugReport(preferences: preferences)
        #expect(!live.summary.contains("Mali"))
        #expect(!live.summary.contains(Host.current().localizedName ?? "\u{0}"))
        #expect(live.model != "?" && live.system.contains("(") && !live.system.contains("?"))
    }
}
