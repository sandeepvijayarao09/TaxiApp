//
//  ProfilePicture.swift
//  TaxiApp
//
//  The rider's photo, kept on the phone.
//
//  Not on the server, and that is a decision rather than an oversight. The
//  name is sixty characters and goes over the same JSON as everything else;
//  a photo is a megabyte of binary that needs multipart handling, a size
//  limit, content-type validation that does not trust the client, and
//  somewhere to put it — and this server keeps its accounts in a dictionary
//  in memory, so "somewhere" would be a heap that empties on restart. A
//  picture that survives the app but not the server is worse than one that
//  plainly lives on the device, so this one plainly lives on the device, and
//  the screen that sets it says so.
//
//  What is written is a re-encoded JPEG no wider than 512 points, not the
//  12-megapixel original the picker hands over: this is drawn at 52 points.
//

import SwiftUI
import Observation
import UIKit

@MainActor
@Observable
final class ProfilePicture {
    /// One per app. The account screen and the editor are looking at the same
    /// file, and two independent readers of one file go out of step.
    static let shared = ProfilePicture()

    private(set) var image: UIImage?

    private let url: URL

    /// Where this store keeps its file. Internal so a test can reopen the
    /// same directory and check what is actually on disk.
    var directory: URL { url.deletingLastPathComponent() }

    /// The directory is an argument so the tests can be given a temporary one.
    /// They were writing to the real Application Support folder, which meant
    /// running the suite on a device deleted that device's actual photo —
    /// harmless here, unforgivable in anything anyone relies on.
    init(directory: URL = .applicationSupportDirectory) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appending(path: "profile-picture.jpg")

        if let data = try? Data(contentsOf: url) {
            image = UIImage(data: data)
        }
    }

    /// Stores what the picker returned, shrunk and re-encoded.
    ///
    /// Throws rather than failing quietly: a photo that silently did not save
    /// looks exactly like one that did until the app is next launched.
    func save(_ data: Data) throws {
        guard let picked = UIImage(data: data) else {
            throw PictureError.notAnImage
        }
        let small = Self.shrink(picked, toFit: 512)
        guard let jpeg = small.jpegData(compressionQuality: 0.8) else {
            throw PictureError.couldNotEncode
        }
        try jpeg.write(to: url, options: .atomic)
        image = small
    }

    func clear() {
        try? FileManager.default.removeItem(at: url)
        image = nil
    }

    /// Scales down, never up, and keeps the aspect ratio. Returns the original
    /// when it is already small enough, so a modest photo is not re-encoded
    /// and softened for nothing.
    private static func shrink(_ image: UIImage, toFit side: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        guard longest > side else { return image }

        let scale = side / longest
        let size = CGSize(width: image.size.width * scale,
                          height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    enum PictureError: LocalizedError {
        case notAnImage
        case couldNotEncode

        var errorDescription: String? {
            switch self {
            case .notAnImage: "That file isn't an image this app can read."
            case .couldNotEncode: "That image couldn't be saved."
            }
        }
    }
}
