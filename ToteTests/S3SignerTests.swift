import Foundation
import Testing
@testable import Tote

/// 用 AWS 文件公布的範例驗證簽名：同樣的金鑰、時間、請求，算出來的簽名要一模一樣。
/// https://docs.aws.amazon.com/AmazonS3/latest/API/sig-v4-header-based-auth.html
/// https://docs.aws.amazon.com/AmazonS3/latest/API/sigv4-query-string-auth.html
struct S3SignerTests {
    private let signer = S3Signer(
        accessKeyID: "AKIAIOSFODNN7EXAMPLE",
        secretAccessKey: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY",
        region: "us-east-1"
    )
    private let date = Date(timeIntervalSince1970: 1_369_353_600) // 2013-05-24T00:00:00Z

    private func signature(_ request: URLRequest) -> String? {
        request.value(forHTTPHeaderField: "Authorization")?.components(separatedBy: "Signature=").last
    }

    @Test("AWS 範例：GET 物件（帶 Range）")
    func getObject() {
        var request = URLRequest(url: URL(string: "https://examplebucket.s3.amazonaws.com/test.txt")!)
        request.httpMethod = "GET"
        request.setValue("bytes=0-9", forHTTPHeaderField: "Range")
        signer.sign(&request, payloadHash: S3Signer.emptyPayloadHash, date: date)
        #expect(signature(request) == "f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41")
        #expect(request.value(forHTTPHeaderField: "Authorization")?.contains(
            "Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request, SignedHeaders=host;range;x-amz-content-sha256;x-amz-date,") == true)
    }

    @Test("AWS 範例：PUT 物件（路徑有特殊字元要編碼）")
    func putObject() {
        let url = URL(string: "https://examplebucket.s3.amazonaws.com/" + S3Signer.encodePath("test$file.text"))!
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("Fri, 24 May 2013 00:00:00 GMT", forHTTPHeaderField: "Date")
        request.setValue("REDUCED_REDUNDANCY", forHTTPHeaderField: "x-amz-storage-class")
        let body = Data("Welcome to Amazon S3.".utf8)
        signer.sign(&request, payloadHash: S3Signer.sha256Hex(body), date: date)
        #expect(signature(request) == "98ad721746da40c64f1a55b78f14c238d841ea1380cd77a1b5971af0ece108bd")
    }

    @Test("AWS 範例：臨時下載連結（24 小時）")
    func presignedURL() {
        let url = signer.presignedURL(for: URL(string: "https://examplebucket.s3.amazonaws.com/test.txt")!,
                                      expires: 86400, date: date)
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.first { $0.name == "X-Amz-Signature" }?.value
                == "aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404")
        #expect(query.first { $0.name == "X-Amz-Expires" }?.value == "86400")
    }

    @Test("網址編碼：中文、空白都編碼，路徑的 / 保留")
    func encoding() {
        #expect(S3Signer.encode("a b/中") == "a%20b%2F%E4%B8%AD")
        #expect(S3Signer.encodePath("tote/k3x9/報告 v2.pdf") == "tote/k3x9/%E5%A0%B1%E5%91%8A%20v2.pdf")
        #expect(S3Signer.encode("A-z_0.9~") == "A-z_0.9~")
    }
}
