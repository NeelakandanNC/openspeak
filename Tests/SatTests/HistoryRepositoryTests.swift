import Foundation
import Testing
@testable import Sat

@Suite("HistoryRepository")
struct HistoryRepositoryTests {

    @Test func insertFetchPrune() async throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("sat-test-\(UUID().uuidString)")
        let paths = PathProvider(
            bundleResources: URL(fileURLWithPath: "."),
            applicationSupport: tmp
        )
        try paths.ensureWritableLayout()
        let db = try Database(url: paths.databaseURL)
        let repo = HistoryRepository(database: db, paths: paths)

        let fresh = Transcript(
            createdAt: Date(),
            sourceLang: "en",
            transcript: "hello world",
            english: "hello world"
        )
        try await repo.insert(fresh)

        let stale = Transcript(
            createdAt: Date().addingTimeInterval(-(HistoryRepository.retention + 86_400)),
            sourceLang: "en",
            transcript: "old",
            english: "old"
        )
        try await repo.insert(stale)

        let allBefore = try await repo.all()
        #expect(allBefore.count == 2)

        let pruned = try await repo.prune()
        #expect(pruned == 1)

        let allAfter = try await repo.all()
        #expect(allAfter.count == 1)
        #expect(allAfter.first?.transcript == "hello world")

        try? FileManager.default.removeItem(at: tmp)
    }
}
