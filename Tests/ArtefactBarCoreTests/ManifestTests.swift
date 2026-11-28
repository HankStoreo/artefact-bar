import Foundation
import Testing

@testable import ArtefactBarCore

@Suite struct ManifestTests {
    let good = """
        {"schema": "artefact-bar.manifest.v1", "synced_at": "2030-03-14T09:00:00Z", "source": "hand",
         "artefacts": [{"url": "https://claude.ai/artifact/FixtureA", "title": "Seed Catalogue",
                        "updated_on": "2030-03-13", "pinned": true, "kind": "web page"},
                       {"url": "https://claude.ai/artifact/FixtureB", "title": "Compost Notes",
                        "updated_on": "2030-03-01"}]}
        """

    func decode(_ s: String) -> Result<Manifest, Manifest.ReadError> {
        Manifest.decode(Data(s.utf8))
    }

    @Test func readsAValidManifestWithDefaults() throws {
        let m = try decode(good).get()
        #expect(m.artefacts.count == 2)
        #expect(m.artefacts[0].pinned)
        #expect(m.artefacts[1].pinned == false)
        #expect(m.artefacts[1].kind == "web page")
        #expect(m.artefacts[1].updatedOn == Fx.day("2030-03-01"))
    }

    @Test func readsV2WithOrderAndUndatedSharedArtefacts() throws {
        let m = try decode(
            """
            {"schema": "artefact-bar.manifest.v2", "synced_at": "2030-03-14T09:00:00Z",
             "source": "hand", "order": "opened",
             "artefacts": [{"url": "https://claude.ai/artifact/FixtureD", "title": "Pond Survey",
                            "shared": true}]}
            """
        ).get()
        #expect(m.orderedByOpening)
        #expect(m.artefacts[0].updatedOn == nil)
        #expect(try decode(good).get().orderedByOpening == false)
    }

    @Test func refusesAnUndatedArtefactOfYourOwn() {
        let r = decode(
            """
            {"schema": "artefact-bar.manifest.v2", "synced_at": "2030-03-14T09:00:00Z",
             "source": "hand",
             "artefacts": [{"url": "https://claude.ai/artifact/FixtureA", "title": "Seed Catalogue"}]}
            """)
        #expect(
            r == .failure(.invalid("missing updated_on for https://claude.ai/artifact/FixtureA")))
    }

    @Test func roundTripsThroughEncoding() throws {
        let m = try decode(good).get()
        let again = try Manifest.decode(m.encoded()).get()
        #expect(again == m)
    }

    @Test func rejectsWrongSchemaAndNonJSON() {
        #expect(decode(#"{"schema": "something.v9"}"#) == .failure(.wrongSchema("something.v9")))
        #expect(decode("not json") == .failure(.unreadable("not JSON")))
    }

    @Test func rejectsBadRows() {
        let base = good.replacingOccurrences(of: "FixtureB", with: "FixtureA")
        guard case .failure(.invalid(let why)) = decode(base) else {
            Issue.record("expected invalid"); return
        }
        #expect(why.contains("duplicate"))
        let badDay = good.replacingOccurrences(of: "2030-03-01", with: "2030-02-30")
        guard case .failure(.invalid) = decode(badDay) else {
            Issue.record("expected invalid day"); return
        }
        let http = good.replacingOccurrences(
            of: "https://claude.ai/artifact/FixtureB", with: "http://x")
        guard case .failure(.invalid) = decode(http) else {
            Issue.record("expected bad url"); return
        }
    }

    @Test func missingFileIsMissing() {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(
            "absent-\(UUID()).json")
        #expect(Manifest.read(from: url) == .failure(.missing))
    }
}
