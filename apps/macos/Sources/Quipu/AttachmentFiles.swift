import Foundation
import TodoCore

struct AttachmentFiles {
    let root: URL
    let store: TodoStore

    func url(of attachment: Attachment) -> URL {
        root.appendingPathComponent(attachment.id).appendingPathComponent(attachment.name)
    }

    func add(_ urls: [URL], to taskID: ID) {
        for url in urls {
            let id = newID()
            let folder = root.appendingPathComponent(id)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let destination = folder.appendingPathComponent(url.lastPathComponent)
                try FileManager.default.copyItem(at: url, to: destination)
                let size = (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                store.addAttachment(Attachment(id: id, taskID: taskID, name: url.lastPathComponent, size: Int64(size)))
            } catch {
                try? FileManager.default.removeItem(at: folder)
                store.lastError = error.localizedDescription
            }
        }
    }

    func removeOrphans() {
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        for folder in folders where store.state.attachments[folder] == nil {
            try? FileManager.default.removeItem(at: root.appendingPathComponent(folder))
        }
    }
}
