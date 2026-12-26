import Foundation
import OSLog

/// Reads and writes habits.json, locally and in iCloud Drive.
///
/// - A local copy is kept in Application Support. The app reads it at launch,
///   so the screen fills at once, and uses it when iCloud is not available
///   (not signed in, or iCloud Drive turned off for this app).
/// - When iCloud is available, the same data is kept in the app's iCloud
///   container (`iCloud.uk.co.dougproctor.Mindful`). Every device signed in to
///   the same Apple Account reads and writes that file.
/// - When another device changes the file, iOS tells this object
///   (`NSFilePresenter`), and it passes the new data to the store to merge.
/// - When 2 devices change the file while offline, iCloud keeps both versions as
///   a conflict. This object merges all versions with `HabitData.merged` and
///   writes the result back, so no device's changes are lost.
nonisolated final class HabitFile: NSObject, NSFilePresenter, @unchecked Sendable {
    static let containerID = "iCloud.uk.co.dougproctor.Mindful"
    private static let fileName = "habits.json"
    private static let logger = Logger(subsystem: "Mindful", category: "HabitFile")

    private let localURL = URL.applicationSupportDirectory.appending(path: fileName)
    /// All file work runs here, one job at a time, off the main thread.
    private let queue = DispatchQueue(label: "Mindful.HabitFile")
    private let lock = NSLock()
    /// The iCloud copy. nil until iCloud has been found, or when it is not available.
    private var _cloudURL: URL?
    /// Set when the iCloud copy exists but cannot be read, for example because a
    /// newer version of the app wrote it. Then this device stops writing to it,
    /// so it does not replace data it does not understand.
    private var cloudBlocked = false
    private var isPresenting = false
    private var onChange: (@MainActor (HabitData) -> Void)?

    let presentedItemOperationQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    var presentedItemURL: URL? {
        lock.lock(); defer { lock.unlock() }
        return _cloudURL
    }

    private var cloudURL: URL? {
        get { presentedItemURL }
        set { lock.lock(); _cloudURL = newValue; lock.unlock() }
    }

    // MARK: Local copy

    /// The local copy, read straight away at launch. Empty when there is none.
    func loadLocal() -> HabitData {
        guard let data = try? Data(contentsOf: localURL) else { return HabitData() }
        do {
            return try JSONDecoder().decode(HabitData.self, from: data)
        } catch {
            // Keep the unreadable file so its data is not overwritten by the next save.
            let backup = localURL.deletingLastPathComponent()
                .appending(path: "habits-unreadable-\(Int(Date.now.timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: localURL, to: backup)
            Self.logger.error("Could not read local habits.json: \(error). Moved it to \(backup.lastPathComponent).")
            return HabitData()
        }
    }

    // MARK: iCloud

    /// Finds the iCloud container and starts listening for changes.
    /// `onChange` receives the iCloud data whenever it is read.
    func start(onChange: @escaping @MainActor (HabitData) -> Void) {
        self.onChange = onChange
        queue.async {
            // This call can take a while, so it must not run on the main thread.
            guard let container = FileManager.default.url(forUbiquityContainerIdentifier: Self.containerID) else {
                Self.logger.notice("iCloud is not available. Using the local file only.")
                return
            }
            self.cloudURL = container.appending(path: Self.fileName)
            self.setPresenting(true)
            self.pull()
        }
    }

    /// iOS asks apps to stop presenting files while in the background, and to
    /// read the file again when they come back.
    func setActive(_ active: Bool) {
        queue.async {
            guard self.cloudURL != nil else { return }
            self.setPresenting(active)
            if active { self.pull() }
        }
    }

    /// Saves to the local copy and, when available, to iCloud.
    func save(_ data: HabitData) {
        queue.async {
            guard let encoded = try? JSONEncoder().encode(data) else { return }
            self.writeLocal(encoded)
            self.writeCloud(encoded)
        }
    }

    private func setPresenting(_ presenting: Bool) {
        guard presenting != isPresenting else { return }
        isPresenting = presenting
        if presenting {
            NSFileCoordinator.addFilePresenter(self)
        } else {
            NSFileCoordinator.removeFilePresenter(self)
        }
    }

    /// Reads the iCloud copy, merging any conflict versions first, and passes it
    /// to the store. Runs on `queue`.
    private func pull() {
        guard let url = cloudURL else { return }
        resolveConflicts(at: url)

        let exists = FileManager.default.fileExists(atPath: url.path)
        let data: HabitData
        if exists {
            guard let read = coordinatedRead(url) else {
                cloudBlocked = true
                Self.logger.error("Could not read the iCloud habits.json. This device will not write to it.")
                return
            }
            cloudBlocked = false
            data = read
        } else {
            // No iCloud copy yet: the store merges this empty data with its own
            // and saves, which creates the iCloud copy.
            data = HabitData()
        }
        if let onChange {
            Task { @MainActor in onChange(data) }
        }
    }

    private func coordinatedRead(_ url: URL) -> HabitData? {
        var result: HabitData?
        var coordinationError: NSError?
        // A coordinated read also downloads the file if only its name is on this device.
        NSFileCoordinator(filePresenter: self).coordinate(readingItemAt: url, options: [], error: &coordinationError) { readURL in
            do {
                result = try JSONDecoder().decode(HabitData.self, from: Data(contentsOf: readURL))
            } catch {
                Self.logger.error("Could not decode the iCloud habits.json: \(error)")
            }
        }
        if let coordinationError {
            Self.logger.error("Could not read the iCloud habits.json: \(coordinationError)")
        }
        return result
    }

    private func writeCloud(_ encoded: Data) {
        guard let url = cloudURL, !cloudBlocked else { return }
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: self).coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { writeURL in
            do {
                try encoded.write(to: writeURL, options: .atomic)
            } catch {
                Self.logger.error("Could not write the iCloud habits.json: \(error)")
            }
        }
        if let coordinationError {
            Self.logger.error("Could not write the iCloud habits.json: \(coordinationError)")
        }
    }

    private func writeLocal(_ encoded: Data) {
        do {
            try FileManager.default.createDirectory(
                at: localURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoded.write(to: localURL, options: [.atomic, .completeFileProtection])
        } catch {
            Self.logger.error("Could not write the local habits.json: \(error)")
        }
    }

    /// Merges every conflict version of the iCloud file into one, writes it, and
    /// marks the conflict as resolved.
    private func resolveConflicts(at url: URL) {
        guard let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !conflicts.isEmpty else { return }
        guard var merged = coordinatedRead(url) else { return }
        for version in conflicts {
            guard let data = try? Data(contentsOf: version.url),
                  let other = try? JSONDecoder().decode(HabitData.self, from: data)
            else {
                Self.logger.error("Could not read a conflict version of habits.json. Leaving the conflict unresolved.")
                return
            }
            merged = HabitData.merged(merged, other)
        }
        guard let encoded = try? JSONEncoder().encode(merged) else { return }
        writeCloud(encoded)
        for version in conflicts { version.isResolved = true }
        try? NSFileVersion.removeOtherVersionsOfItem(at: url)
        Self.logger.notice("Merged \(conflicts.count) conflicting version(s) of habits.json.")
    }

    // MARK: NSFilePresenter

    func presentedItemDidChange() {
        queue.async { self.pull() }
    }

    func presentedItemDidGain(_ version: NSFileVersion) {
        queue.async { self.pull() }
    }

    func accommodatePresentedItemDeletion(completionHandler: @escaping (Error?) -> Void) {
        completionHandler(nil)
    }
}
