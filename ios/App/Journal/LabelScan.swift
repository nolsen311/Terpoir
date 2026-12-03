// SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception
// Copyright (C) 2026 The Terpoir Authors
// See LICENSING.md for the additional permission under GPLv3 section 7.

import SwiftUI
import TerpoirCore
import UIKit
import Vision

/// What a photo says: its text in printed rows (from the core's
/// `group_text_rows`), and the codes on it, classified by the core.
struct PhotoRead {
    var rows: [TextRowData] = []
    var codes: [ScannedCodeData] = []
    /// The upright photo's size in pixels, the rows' coordinates.
    var width: Int32 = 0
    var height: Int32 = 0

    /// The rows' text, top to bottom, as the core's parsers read it.
    var text: String { rows.map(\.text).joined(separator: "\n") }
}

/// Reads a photo on the phone with Apple's Vision framework, as Android
/// reads one with its text engine (docs/design-decisions.md, "Rapid
/// product entry"): Vision's recognizers run on the device and send
/// nothing anywhere. The photo is only ever in memory.
enum PhotoReader {
    /// Symbologies that are two-dimensional, for the core's classification.
    static let twoDimensional: Set<VNBarcodeSymbology> = [.qr, .microQR, .dataMatrix, .aztec, .pdf417, .microPDF417]

    static func read(_ image: UIImage) async -> PhotoRead {
        guard let cgImage = image.cgImage else { return PhotoRead() }
        // Vision's boxes are relative to the upright photo, which for a
        // camera photo is usually the stored one turned a quarter.
        let width = Int((image.size.width * image.scale).rounded())
        let height = Int((image.size.height * image.scale).rounded())
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return await Task.detached(priority: .userInitiated) {
            let text = VNRecognizeTextRequest()
            text.recognitionLevel = .accurate
            text.usesLanguageCorrection = false
            let codes = VNDetectBarcodesRequest()
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation)
            try? handler.perform([text, codes])
            let pieces = (text.results ?? []).compactMap { observation -> TextPieceData? in
                guard let best = observation.topCandidates(1).first else { return nil }
                return PhotoReader.piece(best.string, box: observation.boundingBox, width: width, height: height)
            }
            let scanned = (codes.results ?? []).compactMap { code -> ScannedCodeData? in
                guard let payload = code.payloadStringValue else { return nil }
                return classifyCode(raw: payload, twoDimensional: PhotoReader.twoDimensional.contains(code.symbology))
            }
            var unique: [ScannedCodeData] = []
            for code in scanned where !unique.contains(where: { $0.code == code.code }) { unique.append(code) }
            return PhotoRead(rows: groupTextRows(pieces: pieces), codes: unique, width: Int32(width), height: Int32(height))
        }.value
    }

    /// A Vision box (normalised, origin at the bottom left) in the photo's
    /// pixels, origin at the top left, as the core expects.
    static func piece(_ text: String, box: CGRect, width: Int, height: Int) -> TextPieceData {
        let w = Double(width)
        let h = Double(height)
        return TextPieceData(
            text: text,
            left: Int32((box.minX * w).rounded()),
            top: Int32(((1 - box.maxY) * h).rounded()),
            right: Int32((box.maxX * w).rounded()),
            bottom: Int32(((1 - box.minY) * h).rounded())
        )
    }
}

extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

/// The camera, for one photo kept in memory: never saved to the photo
/// library or to storage.
struct CameraCapture: UIViewControllerRepresentable {
    let onPhoto: (UIImage?) -> Void

    static var available: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPhoto: onPhoto) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onPhoto: (UIImage?) -> Void
        init(onPhoto: @escaping (UIImage?) -> Void) { self.onPhoto = onPhoto }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onPhoto(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onPhoto(nil)
        }
    }
}

/// An amount in thousandths, as the editors show it ("3.5", "20").
func milliText(_ milli: Int64) -> String {
    let value = Double(milli) / 1000
    return value == value.rounded() ? String(Int64(value)) : String(format: "%g", value)
}

/// Thousandths from what was typed; nil for empty, and `.invalid` for text
/// that isn't a number of zero or more.
enum MilliInput: Equatable {
    case empty
    case invalid
    case value(Int64)

    init(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        if trimmed.isEmpty {
            self = .empty
        } else if let number = Double(trimmed), number >= 0, number < 1e12 {
            self = .value(Int64((number * 1000).rounded()))
        } else {
            self = .invalid
        }
    }
}
