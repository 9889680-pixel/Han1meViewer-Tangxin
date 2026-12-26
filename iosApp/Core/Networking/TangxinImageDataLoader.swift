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

/// 包一层 Nuke 默认 DataLoader：`.bnc` 图片下载后整体解密再交给解码器，其余请求原样透传。
final class TangxinImageDataLoader: DataLoading, @unchecked Sendable {
    private let wrapped: DataLoader

    init(wrapped: DataLoader = DataLoader()) {
        self.wrapped = wrapped
    }

    func loadData(
        with request: URLRequest,
        didReceiveData: @escaping (Data, URLResponse) -> Void,
        completion: @escaping (Error?) -> Void
    ) -> Cancellable {
        guard TangxinBNCDecrypt.isBNC(request.url) else {
            return wrapped.loadData(with: request, didReceiveData: didReceiveData, completion: completion)
        }
        // Nuke 的 DataLoader 会按 URLSession 分片多次回调 didReceiveData，
        // 必须把分片全部收齐后再整体解密，否则只有第一片能解出来（封面显示一半灰色）。
        let buffer = TangxinChunkBuffer()
        return wrapped.loadData(with: request) { data, response in
            buffer.append(data, response: response)
        } completion: { error in
            if let error {
                completion(error)
                return
            }
            guard let snapshot = buffer.snapshot() else {
                completion(URLError(.zeroByteResource))
                return
            }
            let plain = TangxinBNCDecrypt.decrypt(snapshot.data) ?? snapshot.data
            didReceiveData(plain, snapshot.response)
            completion(nil)
        }
    }
}

private final class TangxinChunkBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private var response: URLResponse?

    func append(_ chunk: Data, response: URLResponse) {
        lock.lock()
        defer { lock.unlock() }
        data.append(chunk)
        self.response = response
    }

    func snapshot() -> (data: Data, response: URLResponse)? {
        lock.lock()
        defer { lock.unlock() }
        guard let response else { return nil }
        return (data, response)
    }
}
