import UIKit
import UniformTypeIdentifiers

/// HomeClip Share Extension (experimental).
///
/// Copies whatever was shared into the App Group folder "ShareInbox" (one
/// sub-folder per share, marked complete with ".done"). HomeClip imports it
/// the next time it is opened or comes back to the foreground.
final class ShareViewController: UIViewController {
    private let appGroup = "group.com.homeclip.homeclip"
    private let label = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.96)
        label.text = "Wird zu HomeClip hinzugefügt …"
        label.font = .preferredFont(forTextStyle: .headline)
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        handleShare()
    }

    private func handleShare() {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroup
        ) else {
            finish("HomeClip-Erweiterung ist nicht richtig signiert (App-Gruppe fehlt).")
            return
        }
        let target = container
            .appendingPathComponent("ShareInbox", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)

        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
            .flatMap { $0.attachments ?? [] }
        let group = DispatchGroup()
        let lock = NSLock()
        var saved = 0

        for provider in providers {
            group.enter()
            let done: (Bool) -> Void = { ok in
                if ok { lock.lock(); saved += 1; lock.unlock() }
                group.leave()
            }
            let isFile = provider.hasItemConformingToTypeIdentifier(UTType.image.identifier)
                || provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
                || provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
                || provider.hasItemConformingToTypeIdentifier(UTType.data.identifier)
                    && !provider.hasItemConformingToTypeIdentifier(UTType.url.identifier)
                    && !provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier)
            if isFile {
                saveFile(provider, into: target, done: done)
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.url.identifier) { item, _ in
                    let text = (item as? URL)?.absoluteString ?? (item as? String)
                    done(self.saveText(text, into: target))
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) { item, _ in
                    done(self.saveText(item as? String, into: target))
                }
            } else {
                done(false)
            }
        }

        group.notify(queue: .main) {
            if saved > 0 {
                FileManager.default.createFile(
                    atPath: target.appendingPathComponent(".done").path, contents: Data())
                self.finish(saved == 1
                    ? "Zu HomeClip hinzugefügt.\nÖffne HomeClip, um es zu senden."
                    : "\(saved) Elemente zu HomeClip hinzugefügt.\nÖffne HomeClip, um sie zu senden.")
            } else {
                try? FileManager.default.removeItem(at: target)
                self.finish("Nichts gefunden, das HomeClip übernehmen kann.")
            }
        }
    }

    private func saveFile(_ provider: NSItemProvider, into dir: URL, done: @escaping (Bool) -> Void) {
        let type = provider.hasItemConformingToTypeIdentifier(UTType.image.identifier)
            ? UTType.image.identifier
            : (provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
                ? UTType.movie.identifier : UTType.item.identifier)
        provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
            guard let url else { done(false); return }
            var name = url.lastPathComponent
            var destination = dir.appendingPathComponent(name)
            var counter = 2
            while FileManager.default.fileExists(atPath: destination.path) {
                name = "\(counter)_\(url.lastPathComponent)"
                destination = dir.appendingPathComponent(name)
                counter += 1
            }
            let ext = url.pathExtension.lowercased()
            // HEIC cannot be shown on Windows: store photos as JPEG.
            if type == UTType.image.identifier, ext == "heic" || ext == "heif",
               let image = UIImage(contentsOfFile: url.path),
               let jpeg = image.jpegData(compressionQuality: 0.9) {
                let jpegURL = destination.deletingPathExtension().appendingPathExtension("jpg")
                done((try? jpeg.write(to: jpegURL)) != nil)
                return
            }
            do {
                try FileManager.default.copyItem(at: url, to: destination)
                done(true)
            } catch {
                done(false)
            }
        }
    }

    private func saveText(_ text: String?, into dir: URL) -> Bool {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let file = dir.appendingPathComponent(UUID().uuidString + ".homecliptext")
        return (try? text.write(to: file, atomically: true, encoding: .utf8)) != nil
    }

    private func finish(_ message: String) {
        label.text = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            self.extensionContext?.completeRequest(returningItems: nil)
        }
    }
}
