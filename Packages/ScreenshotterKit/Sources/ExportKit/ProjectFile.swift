import AnnotationKit
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

/// The on-disk manifest of a `.screenshotter` project package.
struct ProjectManifest: Codable {
    static let currentVersion = 1

    var version: Int
    var scale: CGFloat
    var cropRect: CGRect
    var beautify: BeautifyStyle
    var annotations: [Annotation]
    var assetIDs: [UUID]
    var sourceApplication: String?
    var createdAt: Date
}

public enum ProjectFileError: LocalizedError {
    case unreadable
    case unsupportedVersion(Int)
    case missingImage

    public var errorDescription: String? {
        switch self {
        case .unreadable: "The project file could not be read."
        case .unsupportedVersion(let version): "This project was created by a newer version (format \(version))."
        case .missingImage: "The project is missing its image."
        }
    }
}

/// Reads and writes re-editable `.screenshotter` packages:
///
/// ```
/// Name.screenshotter/
///   document.json      versioned manifest (annotations, crop, beautify)
///   image.png          the original capture, lossless
///   assets/<uuid>.png  image layers
/// ```
public enum ProjectFile {
    public static let fileExtension = "screenshotter"
    public static let typeIdentifier = "dev.screenshotter.project"

    public static var utType: UTType {
        UTType(exportedAs: typeIdentifier, conformingTo: .package)
    }

    private static let manifestName = "document.json"
    private static let imageName = "image.png"
    private static let assetsName = "assets"

    public static func fileWrapper(for document: AnnotationDocument) throws -> FileWrapper {
        let manifest = ProjectManifest(
            version: ProjectManifest.currentVersion,
            scale: document.scale,
            cropRect: document.cropRect,
            beautify: document.beautify,
            annotations: document.annotations,
            assetIDs: Array(document.assets.keys),
            sourceApplication: document.sourceApplication,
            createdAt: document.createdAt
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let manifestData = try encoder.encode(manifest)
        let imageData = try ImageEncoder.encode(document.baseImage, format: .png, pointScale: document.scale)

        var assetWrappers: [String: FileWrapper] = [:]
        for (id, data) in document.assets {
            assetWrappers["\(id.uuidString).png"] = FileWrapper(regularFileWithContents: data)
        }
        return FileWrapper(directoryWithFileWrappers: [
            manifestName: FileWrapper(regularFileWithContents: manifestData),
            imageName: FileWrapper(regularFileWithContents: imageData),
            assetsName: FileWrapper(directoryWithFileWrappers: assetWrappers),
        ])
    }

    public static func write(_ document: AnnotationDocument, to url: URL) throws {
        let wrapper = try fileWrapper(for: document)
        try wrapper.write(to: url, options: [.atomic], originalContentsURL: nil)
    }

    public static func read(from url: URL) throws -> AnnotationDocument {
        let wrapper = try FileWrapper(url: url, options: .immediate)
        return try read(wrapper)
    }

    public static func read(_ wrapper: FileWrapper) throws -> AnnotationDocument {
        guard wrapper.isDirectory, let files = wrapper.fileWrappers,
            let manifestData = files[manifestName]?.regularFileContents
        else { throw ProjectFileError.unreadable }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let manifest = try decoder.decode(ProjectManifest.self, from: manifestData)
        guard manifest.version <= ProjectManifest.currentVersion else { throw ProjectFileError.unsupportedVersion(manifest.version) }
        guard let imageData = files[imageName]?.regularFileContents,
            let loaded = ImageEncoder.load(data: imageData)
        else { throw ProjectFileError.missingImage }

        var assets: [UUID: Data] = [:]
        if let assetFiles = files[assetsName]?.fileWrappers {
            for id in manifest.assetIDs {
                if let data = assetFiles["\(id.uuidString).png"]?.regularFileContents { assets[id] = data }
            }
        }
        return AnnotationDocument(
            baseImage: loaded.image,
            scale: manifest.scale,
            annotations: manifest.annotations,
            cropRect: manifest.cropRect,
            beautify: manifest.beautify,
            assets: assets,
            sourceApplication: manifest.sourceApplication,
            createdAt: manifest.createdAt
        )
    }
}
