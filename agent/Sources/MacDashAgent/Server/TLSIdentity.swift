// Self-signed TLS identity for encrypted Wi-Fi WebSocket connections (wss://),
// pinned on the phone by its SHA-256 certificate fingerprint via a QR code.

import AppKit
import CoreImage
import CryptoKit
import Foundation
import Security

nonisolated struct TLSIdentity: @unchecked Sendable {
    let identity: SecIdentity
    /// 64-character lowercase hex SHA-256 digest of the DER-encoded certificate.
    let fingerprint: String

    private static let p12Passphrase = "macdash"

    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("MacDash", isDirectory: true)
    }

    static func loadOrCreate(in directory: URL = defaultDirectory) -> TLSIdentity? {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let p12URL = directory.appendingPathComponent("tls.p12")
        let derURL = directory.appendingPathComponent("tls-cert.der")

        if !fm.fileExists(atPath: p12URL.path) || !fm.fileExists(atPath: derURL.path) {
            guard generate(p12URL: p12URL, derURL: derURL, in: directory) else { return nil }
        }
        guard let p12Data = try? Data(contentsOf: p12URL),
              let derData = try? Data(contentsOf: derURL),
              let identity = importIdentity(p12Data: p12Data)
        else { return nil }

        let digest = SHA256.hash(data: derData)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return TLSIdentity(identity: identity, fingerprint: hex)
    }

    static func pairingURI(host: String, port: UInt16, token: String, fingerprint: String) -> String {
        var components = URLComponents()
        components.scheme = "macdash"
        components.host = "pair"
        components.queryItems = [
            URLQueryItem(name: "host", value: host),
            URLQueryItem(name: "port", value: String(port)),
            URLQueryItem(name: "token", value: token),
            URLQueryItem(name: "fp", value: fingerprint),
        ]
        return components.string ?? ""
    }

    private static func generate(p12URL: URL, derURL: URL, in directory: URL) -> Bool {
        let keyURL = directory.appendingPathComponent("tls-key.tmp.pem")
        let certURL = directory.appendingPathComponent("tls-cert.tmp.pem")
        defer {
            try? FileManager.default.removeItem(at: keyURL)
            try? FileManager.default.removeItem(at: certURL)
        }

        guard runOpenSSL([
            "req", "-x509", "-newkey", "rsa:2048", "-nodes",
            "-keyout", keyURL.path,
            "-out", certURL.path,
            "-days", "3650",
            "-subj", "/CN=MacDash",
        ]) else { return false }

        guard runOpenSSL([
            "x509", "-in", certURL.path, "-outform", "DER", "-out", derURL.path,
        ]) else { return false }

        guard runOpenSSL([
            "pkcs12", "-export",
            "-inkey", keyURL.path,
            "-in", certURL.path,
            "-out", p12URL.path,
            "-passout", "pass:\(p12Passphrase)",
        ]) else { return false }

        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: p12URL.path)
        return true
    }

    private static func runOpenSSL(_ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    private static func importIdentity(p12Data: Data) -> SecIdentity? {
        let options: [String: Any] = [kSecImportExportPassphrase as String: p12Passphrase]
        var items: CFArray?
        guard SecPKCS12Import(p12Data as CFData, options as CFDictionary, &items) == errSecSuccess,
              let list = items as? [[String: Any]],
              let first = list.first,
              let raw = first[kSecImportItemIdentity as String]
        else { return nil }
        return (raw as! SecIdentity)
    }
}

enum QRCode {
    /// Generates a crisp, pixel-aligned QR image suitable for the menu bar popover.
    static func image(for text: String, size: CGFloat = 156) -> NSImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scale = size / max(output.extent.width, 1)
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let rep = NSCIImageRep(ciImage: scaled)
        let image = NSImage(size: NSSize(width: size, height: size))
        image.addRepresentation(rep)
        return image
    }
}
