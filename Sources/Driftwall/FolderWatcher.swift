import Foundation

/// Calls `onChange` when something is added, changed or removed in any watched folder.
/// The system tells us, so nothing has to check on a timer. A burst of changes (iCloud
/// delivering a picture, say) becomes one call a couple of seconds later.
final class FolderWatcher {
    private var sources: [String: DispatchSourceFileSystemObject] = [:]
    private var pending: DispatchWorkItem?
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    /// Watches exactly these folders: new ones are added, ones no longer listed are dropped.
    func watch(_ paths: [String]) {
        let wanted = Set(paths)
        for (path, source) in sources where !wanted.contains(path) {
            source.cancel()
            sources[path] = nil
        }
        for path in wanted where sources[path] == nil {
            let descriptor = open(path, O_EVTONLY)
            guard descriptor >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: descriptor, eventMask: [.write, .rename, .delete, .extend], queue: .main)
            source.setEventHandler { [weak self] in self?.fired() }
            source.setCancelHandler { close(descriptor) }
            source.resume()
            sources[path] = source
        }
    }

    func stop() {
        watch([])
        pending?.cancel()
    }

    private func fired() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onChange() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }
}
