import Foundation

extension URL {

    /// Total file size in bytes, or nil if the file can't be stat'd.
    var fileSizeBytes: Int64? {
        let values = try? resourceValues(forKeys: [.fileSizeKey])
        return values?.fileSize.map(Int64.init)
    }

    /// True iff a file (not a directory) exists at this URL.
    var fileExists: Bool {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
        return exists && !isDir.boolValue
    }
}
