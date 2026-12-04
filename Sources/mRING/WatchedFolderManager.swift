import Foundation

/// Surveillance événementielle de dossiers via kqueue (0 % CPU au repos).
final class WatchedFolderManager {
    private var sources: [UUID: DispatchSourceFileSystemObject] = [:]
    private var fileDescriptors: [UUID: Int32] = [:]
    private var knownFiles: [UUID: Set<String>] = [:]
    private var debounceItems: [UUID: DispatchWorkItem] = [:]
    private let queue = DispatchQueue(label: "fr.stephan.mring.watched", qos: .utility)

    var onNewFiles: ((WatchedFolder, [URL]) -> Void)?

    func sync(folders: [WatchedFolder]) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopAllOnQueue()
            for folder in folders where folder.enabled {
                self.startWatching(folder)
            }
        }
    }

    func stopAll() {
        queue.async { [weak self] in
            self?.stopAllOnQueue()
        }
    }

    private func stopAllOnQueue() {
        for (_, item) in debounceItems { item.cancel() }
        debounceItems.removeAll()
        for (_, src) in sources { src.cancel() }
        sources.removeAll()
        fileDescriptors.removeAll()
        knownFiles.removeAll()
    }

    private func startWatching(_ folder: WatchedFolder) {
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }

        let initial = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        knownFiles[folder.id] = initial
        fileDescriptors[folder.id] = fd

        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: queue)
        src.setEventHandler { [weak self] in
            guard let self else { return }
            self.debounceItems[folder.id]?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.scan(folder: folder)
            }
            self.debounceItems[folder.id] = work
            self.queue.asyncAfter(deadline: .now() + 0.7, execute: work)
        }
        src.setCancelHandler {
            close(fd)
        }
        sources[folder.id] = src
        src.resume()
    }

    private func scan(folder: WatchedFolder) {
        let current = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        let prev = knownFiles[folder.id] ?? []
        let added = current.subtracting(prev)
        knownFiles[folder.id] = current

        guard !added.isEmpty else { return }
        let dirURL = URL(fileURLWithPath: folder.path)
        let matching = added
            .filter { !$0.hasPrefix(".") && !$0.contains("_mring") && !$0.hasSuffix(".download") && !$0.hasSuffix(".crdownload") && !$0.hasSuffix(".part") }
            .map { dirURL.appendingPathComponent($0) }
            .filter { url in
                guard FileTypeDetector.mediaKind(for: url) == folder.sourceKind else { return false }
                let sz = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                return sz > 0
            }

        if !matching.isEmpty {
            DispatchQueue.main.async { [weak self] in
                self?.onNewFiles?(folder, matching)
            }
        }
    }
}
