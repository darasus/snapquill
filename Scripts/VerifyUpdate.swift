import CryptoKit
import Foundation

// A valid signature from the wrong CI key would strand existing installations.
let args = CommandLine.arguments
let info = try Data(contentsOf: URL(fileURLWithPath: args[1]))
let plist = try PropertyListSerialization.propertyList(from: info, format: nil) as? [String: Any]
let zip = try Data(contentsOf: URL(fileURLWithPath: args[2]), options: .mappedIfSafe)
guard let encoded = plist?["SUPublicEDKey"] as? String,
      let key = Data(base64Encoded: encoded),
      let signature = Data(base64Encoded: args[3]),
      try Curve25519.Signing.PublicKey(rawRepresentation: key).isValidSignature(signature, for: zip) else {
    print("Update signature does not match the app’s public key.")
    exit(1)
}
