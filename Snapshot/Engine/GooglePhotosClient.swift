import Foundation

/// Thin client over the Google Photos Library API for the two endpoints we need:
///   1. POST /v1/uploads        — stream raw bytes, get back an upload token
///   2. POST /v1/mediaItems:batchCreate — create the user-visible media item
///
/// Reference: https://developers.google.com/photos/library/guides/upload-media
final class GooglePhotosClient {

    enum ClientError: LocalizedError {
        case http(Int, String)
        case missingUploadToken
        case missingMediaItemID
        case malformedResponse

        var errorDescription: String? {
            switch self {
            case .http(let code, let body): return "Google Photos HTTP \(code): \(body)"
            case .missingUploadToken:       return "Google Photos returned an empty upload token."
            case .missingMediaItemID:       return "Google Photos did not return a media item id."
            case .malformedResponse:        return "Unexpected response from Google Photos."
            }
        }
    }

    struct UploadResult {
        let mediaItemID: String
    }

    private let auth: GoogleAuthService
    private let session: URLSession

    init(auth: GoogleAuthService, session: URLSession = .shared) {
        self.auth = auth
        self.session = session
    }

    /// Uploads `fileURL` (photo or video) to Google Photos and returns the resulting media item ID.
    ///
    /// `description` is shown to the user in Google Photos as the item's caption.
    func upload(fileURL: URL, mediaKind: MediaKind, description: String?) async throws -> UploadResult {
        let token = try await auth.validAccessToken()
        let data = try Data(contentsOf: fileURL)
        let uploadToken = try await sendBytes(data, mediaKind: mediaKind,
                                              fileName: fileURL.lastPathComponent,
                                              accessToken: token)
        let id = try await batchCreate(uploadToken: uploadToken,
                                       description: description,
                                       accessToken: token)
        return UploadResult(mediaItemID: id)
    }

    // MARK: - Step 1: raw bytes upload

    private func sendBytes(_ data: Data,
                           mediaKind: MediaKind,
                           fileName: String,
                           accessToken: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://photoslibrary.googleapis.com/v1/uploads")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.setValue(mediaKind.mimeType, forHTTPHeaderField: "X-Goog-Upload-Content-Type")
        request.setValue("raw", forHTTPHeaderField: "X-Goog-Upload-Protocol")
        request.setValue(fileName, forHTTPHeaderField: "X-Goog-Upload-File-Name")
        request.httpBody = data

        let (responseData, response) = try await session.data(for: request)
        try Self.assertSuccess(response, data: responseData)
        guard let token = String(data: responseData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty else {
            throw ClientError.missingUploadToken
        }
        return token
    }

    // MARK: - Step 2: batchCreate

    private func batchCreate(uploadToken: String,
                             description: String?,
                             accessToken: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://photoslibrary.googleapis.com/v1/mediaItems:batchCreate")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "newMediaItems": [
                [
                    "description": description ?? "",
                    "simpleMediaItem": [
                        "uploadToken": uploadToken
                    ]
                ]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        try Self.assertSuccess(response, data: data)

        // Response shape (relevant subset):
        // { "newMediaItemResults": [ { "mediaItem": { "id": "..." }, "status": { ... } } ] }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = root["newMediaItemResults"] as? [[String: Any]],
              let first = results.first
        else { throw ClientError.malformedResponse }

        if let status = first["status"] as? [String: Any],
           let code = status["code"] as? Int, code != 0 {
            let message = (status["message"] as? String) ?? "Google Photos rejected the upload."
            throw ClientError.http(code, message)
        }

        guard let mediaItem = first["mediaItem"] as? [String: Any],
              let id = mediaItem["id"] as? String else {
            throw ClientError.missingMediaItemID
        }
        return id
    }

    // MARK: -

    private static func assertSuccess(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw ClientError.malformedResponse }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "<binary>"
            throw ClientError.http(http.statusCode, body)
        }
    }
}
