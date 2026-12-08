import Foundation
import GxuFoundation
import Security

public enum ZfcaRSA {
    public static func encrypt(password: String, exponentHex: String, modulusHex: String) throws -> String {
        let modulus = Array(try bytes(fromHex: modulusHex).drop { $0 == 0 })
        let exponent = Array(try bytes(fromHex: exponentHex).drop { $0 == 0 })
        guard modulus.count >= 4, !exponent.isEmpty, let key = makeKey(modulus: modulus, exponent: exponent) else {
            throw GxuError.invalidData("统一认证公钥无效")
        }
        let chunkSize = 2 * ((modulus.count + 1) / 2 - 1)
        var plain = password.utf16.reversed().map { UInt8(truncatingIfNeeded: $0) }
        while plain.count % chunkSize != 0 { plain.append(0) }

        return try stride(from: 0, to: plain.count, by: chunkSize).map { start in
            let input = Data(repeating: 0, count: modulus.count - chunkSize) + Data(plain[start..<start + chunkSize].reversed())
            var error: Unmanaged<CFError>?
            guard let out = SecKeyCreateEncryptedData(key, .rsaEncryptionRaw, input as CFData, &error) as Data? else {
                throw GxuError.invalidData("统一认证密码加密失败")
            }
            return hexDigits(out)
        }.joined(separator: " ")
    }

    static func hexDigits(_ data: Data) -> String {
        var bytes = [UInt8](data)
        if bytes.count % 2 == 1 { bytes.insert(0, at: 0) }
        while bytes.count >= 2, bytes[0] == 0, bytes[1] == 0 { bytes.removeFirst(2) }
        return bytes.isEmpty ? "0000" : bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func bytes(fromHex hex: String) throws -> [UInt8] {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        let padded = trimmed.count % 2 == 1 ? "0" + trimmed : trimmed
        return try stride(from: 0, to: padded.count, by: 2).map { offset in
            let start = padded.index(padded.startIndex, offsetBy: offset)
            let end = padded.index(start, offsetBy: 2)
            guard let byte = UInt8(padded[start..<end], radix: 16) else { throw GxuError.invalidData("统一认证公钥无效") }
            return byte
        }
    }

    private static func makeKey(modulus: [UInt8], exponent: [UInt8]) -> SecKey? {
        func length(_ n: Int) -> [UInt8] {
            if n < 0x80 { return [UInt8(n)] }
            let bytes = withUnsafeBytes(of: UInt32(n).bigEndian, Array.init).drop { $0 == 0 }
            return [0x80 | UInt8(bytes.count)] + bytes
        }
        func integer(_ bytes: [UInt8]) -> [UInt8] {
            let body = (bytes.first ?? 0) & 0x80 != 0 ? [0] + bytes : bytes
            return [0x02] + length(body.count) + body
        }
        let body = integer(modulus) + integer(exponent)
        let der = Data([0x30] + length(body.count) + body)
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits as String: modulus.count * 8,
        ]
        return SecKeyCreateWithData(der as CFData, attributes as CFDictionary, nil)
    }
}
