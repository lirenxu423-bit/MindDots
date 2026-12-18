// Verify the feed and ZIP using only the public key pinned in the built app.
// Usage: swift scripts/verify-update.swift build/MindMyFiles.app build/dist
import Foundation
import CryptoKit

func require(_ ok: Bool, _ reason: String) {
    if !ok {
        FileHandle.standardError.write(Data(("Failed: " + reason + "\n").utf8))
        exit(1)
    }
}

let args = CommandLine.arguments
require(args.count == 3, "expected app bundle and archive directory")
let folder = URL(fileURLWithPath: args[2], isDirectory: true)
let plist = try Data(contentsOf: URL(fileURLWithPath: args[1]).appendingPathComponent("Contents/Info.plist"))
let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as! [String: Any]
let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: info["SUPublicEDKey"] as! String)!)
let feed = try Data(contentsOf: folder.appendingPathComponent("appcast.xml"))
guard let marker = feed.range(of: Data("<!-- sparkle-signatures:".utf8)),
      let tail = String(data: feed[marker.lowerBound...], encoding: .utf8),
      let line = tail.components(separatedBy: "\n").first(where: { $0.hasPrefix("edSignature: ") }),
      let signature = Data(base64Encoded: String(line.dropFirst("edSignature: ".count))) else {
    require(false, "missing feed signature")
    exit(1)
}
let xml = feed.prefix(marker.lowerBound)
require(publicKey.isValidSignature(signature, for: xml), "invalid feed signature")
let doc = try XMLDocument(data: xml)
let channel = doc.rootElement()?.elements(forName: "channel").first
let item = channel?.elements(forName: "item").first
let link = item?.elements(forName: "enclosure").first
let identifier = info["CFBundleIdentifier"] as! String
let version = info["CFBundleShortVersionString"] as! String
let build = info["CFBundleVersion"] as! String
let archive = "MindMyFiles-\(version)-arm64.zip"
let base = "https://github.com/lirenxu423-bit/MindMyFiles/releases/"
require(channel?.elements(forName: "sparkle:bundleIdentifier").first?.stringValue == identifier, "different app")
require(item?.elements(forName: "sparkle:version").first?.stringValue == build, "build number")
require(item?.elements(forName: "sparkle:shortVersionString").first?.stringValue == version, "version")
require(link?.attribute(forName: "url")?.stringValue == base + "download/v\(version)/" + archive, "archive URL")
let bytes = try Data(contentsOf: folder.appendingPathComponent(archive))
require(link?.attribute(forName: "length")?.stringValue == String(bytes.count), "archive size")
let sig = Data(base64Encoded: link?.attribute(forName: "sparkle:edSignature")?.stringValue ?? "") ?? Data()
require(publicKey.isValidSignature(sig, for: bytes), "invalid archive signature")
print("Verified signed feed and ZIP for \(identifier) \(version) (\(build))")
