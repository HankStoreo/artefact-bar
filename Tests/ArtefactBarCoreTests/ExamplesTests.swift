import Foundation
import Testing

@testable import ArtefactBarCore

/// The files in examples/ document the public formats, so they must always parse.
@Suite struct ExamplesTests {
    static func example(_ name: String) throws -> Data {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try Data(
            contentsOf: root.appendingPathComponent("examples").appendingPathComponent(name))
    }

    @Test func exampleManifestParses() throws {
        let m = try Manifest.decode(Self.example("artefacts.json")).get()
        #expect(m.artefacts.count == 4 && m.orderedByOpening)
        #expect(m.artefacts.last?.shared == true && m.artefacts.last?.updatedOn == nil)
    }

    @Test func exampleCategoriesParseAndAssign() throws {
        let config = try CategoryConfig.decode(Self.example("categories.json")).get()
        let c = try Categoriser.make(config).get()
        #expect(c.order.first == "Build Trackers")
        let a = Artefact(
            url: "https://claude.ai/artifact/X", title: "Bike Rack Mockup", updatedOn: Fx.today)
        #expect(c.category(for: a) == "Prototypes")
        #expect(config.hidden == ["https://claude.ai/artifact/ExampleHidden01"])
    }
}
