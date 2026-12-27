import AppKit

enum Output {
    private static let folderKey = "saveFolder"

    static var folder: URL {
        get {
            if let path = UserDefaults.standard.string(forKey: folderKey) { return URL(fileURLWithPath: path) }
            return FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Blitzbild")
        }
        set { UserDefaults.standard.set(newValue.path, forKey: folderKey) }
    }

    static func bitmap(_ image: CGImage, scale: CGFloat) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(cgImage: image)
        // Die Größe in Punkten sorgt für die richtige DPI-Angabe bei Retina-Bildern.
        rep.size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        return rep
    }

    static func copy(_ shot: Shot, to pasteboard: NSPasteboard = .general) -> Bool {
        guard let png = shot.png, let tiff = bitmap(shot.image, scale: shot.scale).tiffRepresentation else { return false }
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        item.setData(tiff, forType: .tiff)
        return pasteboard.writeObjects([item])
    }

    static func copy(_ text: String, to pasteboard: NSPasteboard = .general) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    static func save(_ shot: Shot, in folder: URL = folder, date: Date = Date()) throws -> URL {
        guard let png = shot.png else { throw CocoaError(.fileWriteUnknown) }
        let url = try newFile("Screenshot", "png", in: folder, date: date)
        try png.write(to: url, options: .withoutOverwriting)
        return url
    }

    /// Freier Dateiname mit Datum; legt den Ordner bei Bedarf an.
    static func newFile(_ prefix: String, _ type: String, in folder: URL = folder, date: Date = Date()) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'um' HH.mm.ss"
        let name = "\(prefix) \(formatter.string(from: date))"
        var url = folder.appendingPathComponent("\(name).\(type)")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(name) (\(number)).\(type)")
            number += 1
        }
        return url
    }
}
