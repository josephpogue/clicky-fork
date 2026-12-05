import Foundation
import Testing
@testable import ClickyCore

/// The notes folder's top folder is lowercase `wiki/` (renamed 2026-12-01). The temp disk ignores letter
/// case, which is how the bug hides, so these tests assert on the names git tracks, not on file existence.
@Suite struct VaultWikiCaseTests {
    private func makeTemporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("clicky-wiki-case-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.resolvingSymlinksInPath()
    }

    @discardableResult
    private func git(_ arguments: [String], in folder: URL) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git", "-C", folder.path] + arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(process.terminationStatus == 0, "git \(arguments.joined(separator: " ")) failed: \(text)")
        return text
    }

    /// A git vault whose tracked project page lives under lowercase `wiki/Projects/`.
    private func makeTrackedWikiVault(projectSlug: String = "clicky-fork") throws -> URL {
        let vault = try makeTemporaryFolder()
        let projectsFolder = vault.appendingPathComponent("wiki/Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: projectsFolder, withIntermediateDirectories: true)
        try "# Clicky Fork\n\nA menu-bar helper.\n".write(
            to: projectsFolder.appendingPathComponent("\(projectSlug).md"), atomically: true, encoding: .utf8)
        try git(["init", "-q"], in: vault)
        try git(["config", "user.email", "test@example.com"], in: vault)
        try git(["config", "user.name", "Test"], in: vault)
        try git(["config", "commit.gpgsign", "false"], in: vault)
        try git(["add", "--", "wiki/Projects/\(projectSlug).md"], in: vault)
        try git(["commit", "-q", "-m", "seed"], in: vault)
        return vault
    }

    private func saveInput(vault: URL, project: String?) -> VaultSaveInput {
        VaultSaveInput(
            vaultRoot: vault, date: "2026-12-04", title: "Demo session", slug: "demo",
            project: project, questionShotFiles: [], isDryRun: false)
    }

    @Test func saveWithProjectCommitsTheLowercaseWikiPage() throws {
        let vault = try makeTrackedWikiVault()
        defer { try? FileManager.default.removeItem(at: vault) }

        let outcome = VaultSessionSaver.save(saveInput(vault: vault, project: "clicky-fork")) { _ in "log body\n" }
        let result = try outcome.get()

        #expect(result.committed == true)
        #expect(result.commitError == nil)
        let committedFiles = try git(["log", "-1", "--name-only", "--format="], in: vault)
            .split(separator: "\n").map(String.init)
        #expect(committedFiles.contains("wiki/Projects/clicky-fork.md"))
        #expect(committedFiles.contains("_sources/sessions/2026-12-04-demo.md"))
        #expect(try git(["status", "--porcelain"], in: vault).isEmpty)

        let pageText = try String(contentsOf: vault.appendingPathComponent("wiki/Projects/clicky-fork.md"), encoding: .utf8)
        #expect(pageText.contains("[[2026-12-04-demo|2026-12-04 Demo session]]"))
    }

    @Test func saveResultProjectPageIsUnderLowercaseWiki() throws {
        let vault = try makeTrackedWikiVault()
        defer { try? FileManager.default.removeItem(at: vault) }

        let result = try VaultSessionSaver.save(saveInput(vault: vault, project: "clicky-fork")) { _ in "log\n" }.get()

        #expect(result.projectPage?.path.hasSuffix("/wiki/Projects/clicky-fork.md") == true)
    }

    @Test func dryRunReportsLowercaseWikiPageAndWritesNothing() throws {
        let vault = try makeTrackedWikiVault()
        defer { try? FileManager.default.removeItem(at: vault) }
        var input = saveInput(vault: vault, project: "clicky-fork")
        input.isDryRun = true

        let result = try VaultSessionSaver.save(input) { _ in "log\n" }.get()

        #expect(result.projectPage?.path.hasSuffix("/wiki/Projects/clicky-fork.md") == true)
        #expect(result.committed == false)
        #expect(try git(["status", "--porcelain"], in: vault).isEmpty)
    }

    @Test func saveWithNoProjectCommitsOnlyTheNoteOnAWikiVault() throws {
        let vault = try makeTrackedWikiVault()
        defer { try? FileManager.default.removeItem(at: vault) }
        let pageBefore = try String(contentsOf: vault.appendingPathComponent("wiki/Projects/clicky-fork.md"), encoding: .utf8)

        let result = try VaultSessionSaver.save(saveInput(vault: vault, project: nil)) { _ in "log\n" }.get()

        #expect(result.committed == true)
        #expect(result.commitError == nil)
        #expect(result.projectPage == nil)
        let committedFiles = try git(["log", "-1", "--name-only", "--format="], in: vault)
            .split(separator: "\n").map(String.init)
        #expect(committedFiles == ["_sources/sessions/2026-12-04-demo.md"])
        let pageAfter = try String(contentsOf: vault.appendingPathComponent("wiki/Projects/clicky-fork.md"), encoding: .utf8)
        #expect(pageAfter == pageBefore)
    }

    @Test func saveWithUnknownProjectIsRefusedBeforeWriting() throws {
        let vault = try makeTrackedWikiVault()
        defer { try? FileManager.default.removeItem(at: vault) }

        let outcome = VaultSessionSaver.save(saveInput(vault: vault, project: "no-such-project")) { _ in "log\n" }

        #expect(outcome == .failure(.unknownProject("no-such-project")))
        #expect(!FileManager.default.fileExists(atPath: vault.appendingPathComponent("_sources").path))
    }

    @Test func saveInAFolderThatIsNotAGitRepoKeepsFilesAndSaysWhyNotCommitted() throws {
        let vault = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: vault) }
        let projectsFolder = vault.appendingPathComponent("wiki/Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: projectsFolder, withIntermediateDirectories: true)
        try "# Clicky Fork\n".write(
            to: projectsFolder.appendingPathComponent("clicky-fork.md"), atomically: true, encoding: .utf8)

        let result = try VaultSessionSaver.save(saveInput(vault: vault, project: "clicky-fork")) { _ in "log\n" }.get()

        #expect(result.committed == false)
        #expect(result.commitError?.isEmpty == false)
        #expect(FileManager.default.fileExists(atPath: result.notePath.path))
    }

    @Test func projectListReadsSlugsFromLowercaseWikiProjects() throws {
        let vault = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: vault) }
        let projectsFolder = vault.appendingPathComponent("wiki/Projects", isDirectory: true)
        try FileManager.default.createDirectory(at: projectsFolder, withIntermediateDirectories: true)
        for slug in ["clicky-fork", "alpha"] {
            try "# \(slug)\n".write(
                to: projectsFolder.appendingPathComponent("\(slug).md"), atomically: true, encoding: .utf8)
        }

        #expect(VaultProjects.list(vaultRoot: vault) == ["alpha", "clicky-fork"])
        #expect(VaultProjects.suggest(
            vaultRoot: vault, title: "clicky fork", summary: nil, questions: [], appNames: []) == "clicky-fork")
    }

    @Test func serviceMapPutsLowercaseWikiIndexFirst() throws {
        let notes = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: notes) }
        let wikiFolder = notes.appendingPathComponent("wiki", isDirectory: true)
        try FileManager.default.createDirectory(at: wikiFolder, withIntermediateDirectories: true)
        try "# Index\n".write(to: wikiFolder.appendingPathComponent("index.md"), atomically: true, encoding: .utf8)

        let paths = BrainServiceMapPaths.make(
            notesFolder: notes, searchFolders: [notes], registryPaths: ["/elsewhere/registry.md"])

        #expect(paths.count == 2)
        #expect(paths.first?.hasSuffix("/wiki/index.md") == true)
        #expect(paths.last == "/elsewhere/registry.md")
    }
}
