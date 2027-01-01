import Darwin
import Foundation

// One request per Unix connection. EOF terminates each direction.
enum LocalChannel {
  static var directory: URL {
    #if MCP_TEST
    URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    #else
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("lanscaner/MCP", isDirectory: true)
    #endif
  }
  static var path: String { directory.appendingPathComponent("bridge.sock").path }

  static func socket(listening: Bool) throws -> Int32 {
    if listening {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
    }
    var info = stat()
    guard lstat(directory.path, &info) == 0, info.st_uid == geteuid(),
      info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o077 == 0
    else { throw POSIXError(.EACCES) }
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    let bytes = path.utf8CString.map(UInt8.init(bitPattern:))
    guard bytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
    withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes) }
    let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw POSIXError(.EMFILE) }
    do {
      try configure(fd)
      if listening {
        if lstat(path, &info) == 0 {
          guard info.st_mode & S_IFMT == S_IFSOCK, info.st_uid == geteuid() else { throw POSIXError(.EADDRINUSE) }
          do {
            let live = try socket(listening: false)
            close(live)
            throw POSIXError(.EADDRINUSE)
          } catch POSIXError.ECONNREFUSED { unlink(path) }
        }
      }
      let result = withUnsafePointer(to: &addr) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
          let size = socklen_t(MemoryLayout<sockaddr_un>.size)
          return listening ? bind(fd, $0, size) : connect(fd, $0, size)
        }
      }
      guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
      if listening {
        guard listen(fd, 8) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw POSIXError(.EIO) }
      } else { try verify(fd) }
      return fd
    } catch { close(fd); throw error }
  }

  static func verify(_ fd: Int32) throws {
    var uid: uid_t = 0
    var gid: gid_t = 0
    guard getpeereid(fd, &uid, &gid) == 0, uid == geteuid() else { throw POSIXError(.EACCES) }
  }

  static func configure(_ fd: Int32) throws {
    var timeout = timeval(tv_sec: 4, tv_usec: 0)
    var enabled: Int32 = 1
    let size = socklen_t(MemoryLayout<timeval>.size)
    guard fcntl(fd, F_SETFD, FD_CLOEXEC) == 0,
      setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, 4) == 0,
      setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, size) == 0,
      setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, size) == 0 else { throw POSIXError(.EIO) }
  }

  static func send(_ data: Data, to fd: Int32) throws {
    try data.withUnsafeBytes { buffer in
      var offset = 0
      while offset < buffer.count {
        let n = write(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
        guard n > 0 else { throw POSIXError(.EIO) }
        offset += n
      }
    }
    shutdown(fd, SHUT_WR)
  }

  static func receive(_ fd: Int32, limit: Int) throws -> Data {
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 8192)
    while true {
      let n = read(fd, &buffer, buffer.count)
      if n == 0 { return data }
      guard n > 0, data.count + n <= limit else { throw POSIXError(.EIO) }
      data.append(contentsOf: buffer.prefix(n))
    }
  }
}

enum InventoryCommand: String, CaseIterable {
  case compare_scans, device_history, update_database, set_device_name, export_csv, monitor_network

  func accepts(_ args: [String: Any]) -> Bool {
    switch self {
    case .compare_scans:
      if args.isEmpty { return true }
      guard args.count == 2, let older = args["older"] as? String, let newer = args["newer"] as? String,
        let a = UUID(uuidString: older), let b = UUID(uuidString: newer) else { return false }
      return a != b
    case .device_history, .set_device_name:
      guard let id = args["id"] as? String, (1...512).contains(id.count) else { return false }
      if self == .device_history { return args.count == 1 }
      guard args.count == 2, let name = args["name"] as? String else { return false }
      return name.utf8.count <= 255 && name.rangeOfCharacter(from: .controlCharacters) == nil
        && name == name.trimmingCharacters(in: .whitespacesAndNewlines)
    case .monitor_network:
      guard args.count == 1, let n = args["minutes"] as? NSNumber,
        CFGetTypeID(n) != CFBooleanGetTypeID(), let minutes = n as? Int else { return false }
      return [0, 1, 5, 15].contains(minutes)
    case .export_csv, .update_database: return args.isEmpty
    }
  }
}
