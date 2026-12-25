import Foundation

/// Loads one cover into a temporary file, within a size and a time limit and only over encrypted connections.
final class CoverDownload: NSObject, URLSessionDownloadDelegate {
    /// Covers are small. The limit keeps a wrong address from using up the listener's data plan.
    static let maximumBytes: Int64 = 5_000_000
    /// iOS allows about 30 seconds for the whole notification.
    private static let timeLimit: TimeInterval = 10
    /// Image types iOS accepts as an attachment. It recognizes them by the file name.
    private static let fileExtensions = ["image/jpeg": "jpg", "image/png": "png", "image/gif": "gif"]

    /// Receives the file, and `nil` once at the end.
    private let completion: @Sendable (URL?) -> Void

    /// Keeps the handler until the session releases its delegate.
    private init(completion: @escaping @Sendable (URL?) -> Void) {
        self.completion = completion
    }

    /**
     Starts a download.
     - Parameters:
       - url: Encrypted address of the cover.
       - configuration: Session without stored cookies or cache. Tests supply their own.
       - completion: Receives the file as soon as it is complete, which then belongs to the receiver. The end of the
         download is always reported with `nil`, also after a file.
     - Returns: Session to cancel when the time is up.
     */
    static func start(_ url: URL, configuration: URLSessionConfiguration = .ephemeral,
                      completion: @escaping @Sendable (URL?) -> Void) -> URLSession {
        configuration.timeoutIntervalForResource = timeLimit
        let session = URLSession(configuration: configuration, delegate: CoverDownload(completion: completion), delegateQueue: nil)
        session.downloadTask(with: url).resume()
        session.finishTasksAndInvalidate()
        return session
    }

    /// Rejects a redirect to an unencrypted address. Its own response then ends the download without a cover.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url?.scheme?.lowercased() == "https" ? request : nil)
    }

    /// Stops as soon as the announced or the received size is too large.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if max(totalBytesWritten, totalBytesExpectedToWrite) > Self.maximumBytes { downloadTask.cancel() }
    }

    /// Keeps a complete image under a name that tells its type. The system deletes the original afterwards.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let response = downloadTask.response as? HTTPURLResponse, response.statusCode == 200,
              let type = response.mimeType?.lowercased(), let fileExtension = Self.fileExtensions[type],
              let size = try? location.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= Self.maximumBytes
        else { return }
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension(fileExtension)
        guard (try? FileManager.default.moveItem(at: location, to: file)) != nil else { return }
        completion(file)
    }

    /// Reports the end, whether or not there was a cover.
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        completion(nil)
    }
}
