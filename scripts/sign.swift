// Store signing tool (build with: swiftc scripts/sign.swift -o .build/sign).
//   sign keygen <private-key-file> <public-key-file>     once; the private key never leaves this Mac or goes in git
//   sign sign <private-key-file> <prefix> <file>          prints the base64 signature of prefix + file bytes
import CryptoKit
import Foundation

let a = CommandLine.arguments
func fail(_ m: String) -> Never { FileHandle.standardError.write(Data((m + "\n").utf8)); exit(1) }
guard a.count >= 4 else { fail("usage: sign keygen|sign ...") }
switch a[1] {
case "keygen":
    let k = Curve25519.Signing.PrivateKey()
    try! k.rawRepresentation.base64EncodedString().write(toFile: a[2], atomically: true, encoding: .utf8)
    chmod(a[2], 0o600)
    try! k.publicKey.rawRepresentation.base64EncodedString().write(toFile: a[3], atomically: true, encoding: .utf8)
case "sign":
    guard a.count == 5, let raw = (try? String(contentsOfFile: a[2], encoding: .utf8)).flatMap({ Data(base64Encoded: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }),
          let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw), let body = FileManager.default.contents(atPath: a[4]) else { fail("bad key or file") }
    print(try! k.signature(for: Data(a[3].utf8) + body).base64EncodedString())
default: fail("unknown command")
}
