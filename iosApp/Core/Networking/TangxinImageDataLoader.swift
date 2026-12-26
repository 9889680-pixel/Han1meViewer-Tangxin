import CommonCrypto
import Foundation
import Nuke

/// 糖心Vlog 封面图使用 `.bnc` 后缀的 AES-128-ECB 加密文件（PKCS7），
/// 直接在 Nuke 的 DataLoader 层解密，UI 代码无需改动。
enum TangxinBNCDecrypt {
    private static let keyBytes: [UInt8] = Array("525202f9149e061d".utf8)

    static func isBNC(_ url: URL?) -> Bool {
        url?.pathExtension.lowercased() == "bnc"
    }

    static func decrypt(_ data: Data) -> Data? {
        guard data.count > kCCBlockSizeAES128 else { return nil }
        let outCapacity = data.count + kCCBlockSizeAES128
        var out = [UInt8](repeating: 0, count: outCapacity)
        var outLength = 0
        let status = data.withUnsafeBytes { rawBuffer -> CCCryptorStatus in
            guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress else {
                return CCCryptorStatus(kCCParamError)
            }
            return CCCrypt(
                CCOperation(kCCDecrypt),
                CCAlgorithm(kCCAlgorithmAES),
                CCOptions(kCCOptionPKCS7Padding | kCCOptionECBMode),
                keyBytes,
                keyBytes.count,
                nil,
                base,
                data.count,
                &out,
                outCapacity,
                &outLength
            )
        }
        guard status == kCCSuccess, outLength > 0 else { return nil }
        return Data(out.prefix(outLength))
    }
}

/// 包一层 Nuke 默认 DataLoader：`.bnc` 图片下载后解密再交给解码器，其余请求原样透传。
final class TangxinImageDataLoader: DataLoading, @unchecked Sendable {
    private let wrapped: DataLoader

    init(wrapped: DataLoader = DataLoader()) {
        self.wrapped = wrapped
    }

    func loadData(
        with request: URLRequest,
        didReceiveData: @escaping @Sendable (Data, URLResponse) -> Void,
        completion: @escaping @Sendable (Error?) -> Void
    ) -> Cancellable {
        guard TangxinBNCDecrypt.isBNC(request.url) else {
            return wrapped.loadData(with: request, didReceiveData: didReceiveData, completion: completion)
        }
        return wrapped.loadData(with: request) { data, response in
            if let plain = TangxinBNCDecrypt.decrypt(data) {
                didReceiveData(plain, response)
            } else {
                didReceiveData(data, response)
            }
        } completion: { error in
            completion(error)
        }
    }
}
