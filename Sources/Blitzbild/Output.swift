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

    static func copy(_ image: CGImage, scale: CGFloat, to pasteboard: NSPasteboard = .general) -> Bool {
        let rep = bitmap(image, scale: scale)
        guard let png = rep.representation(using: .png, properties: [:]), let tiff = rep.tiffRepresentation else { return false }
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        item.setData(tiff, forType: .tiff)
        return pasteboard.writeObjects([item])
    }

    static func save(_ image: CGImage, scale: CGFloat, in folder: URL = folder, date: Date = Date()) throws -> URL {
        guard let png = bitmap(image, scale: scale).representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'um' HH.mm.ss"
        let name = "Screenshot \(formatter.string(from: date))"
        var url = folder.appendingPathComponent("\(name).png")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(name) (\(number)).png")
            number += 1
        }
        try png.write(to: url, options: .withoutOverwriting)
        return url
    }
}
