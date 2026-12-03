#!/usr/bin/env swift
import CryptoKit
import Foundation

// Pure Swift Curve25519 EdDSA signer for Sparkle 2 release enclosures.
// Usage: SPARKLE_EDDSA_PRIVATE_KEY=<base64-key> swift Scripts/sign-eddsa.swift <archive-path>

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: sign-eddsa.swift <file-path>\n", stderr)
    exit(1)
}

guard let rawKey = ProcessInfo.processInfo.environment["SPARKLE_EDDSA_PRIVATE_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
      !rawKey.isEmpty,
      let keyBytes = Data(base64Encoded: rawKey)
else {
    fputs("ERROR: SPARKLE_EDDSA_PRIVATE_KEY environment variable is missing or invalid base64.\n", stderr)
    exit(1)
}

let seed: Data = keyBytes.count >= 32 ? Data(keyBytes.prefix(32)) : keyBytes

do {
    let privateKey = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
    let fileURL = URL(fileURLWithPath: CommandLine.arguments[1])
    let payload = try Data(contentsOf: fileURL)
    let signature = try privateKey.signature(for: payload)
    print(signature.base64EncodedString())
} catch {
    fputs("ERROR: Failed to sign archive: \(error)\n", stderr)
    exit(1)
}
