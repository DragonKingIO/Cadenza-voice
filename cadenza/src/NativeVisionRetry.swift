import Foundation
import CoreGraphics
import ImageIO
import Darwin

enum NativeVisionRetry {
    // Allow for cold Vision model initialization. Keep the entire transfer and
    // recognition bounded, even if the child fails before consuming the image.
    private static let budget = DispatchTimeInterval.seconds(26)
    private static let inputLimit = 64 * 1024 * 1024
    private static let outputLimit = 8 * 1024 * 1024
    private static let pixelLimit = 40_000_000
    private static let pngType = "public.png" as CFString

    private struct WireLine: Codable {
        let text: String
        let box: CGRect
    }

    static let standardFlag = "--native-vision-stdin"
    static let recoveryFlag = "--native-vision-recovery-stdin"

    static func retry(_ image: CGImage, pass: VisionOCREngine.Pass) -> [OCRLine]? {
        #if arch(x86_64)
        var translated: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0,
              size == MemoryLayout<Int32>.size, translated == 1,
              let executable = Bundle.main.executableURL, executable.isFileURL,
              executable.path.hasPrefix("/"),
              validSize(image.width, image.height) else { return nil }

        let png = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(png, pngType, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination), png.length > 0,
              png.length <= inputLimit else { return nil }

        let input = Pipe()
        let output = Pipe()
        let writer = input.fileHandleForWriting
        let reader = output.fileHandleForReading
        defer {
            try? writer.close()
            try? reader.close()
            try? input.fileHandleForReading.close()
            try? output.fileHandleForWriting.close()
        }
        guard prepare(writer.fileDescriptor, writing: true),
              prepare(reader.fileDescriptor, writing: false) else { return nil }

        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/arch")
        child.arguments = ["-arm64", executable.path, pass == .recovery ? recoveryFlag : standardFlag]
        child.standardInput = input.fileHandleForReading
        child.standardOutput = output.fileHandleForWriting
        child.standardError = FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)
        child.terminationHandler = { _ in exited.signal() }
        let deadline = DispatchTime.now() + budget
        do {
            try child.run()
            defer {
                if child.isRunning { _ = Darwin.kill(child.processIdentifier, SIGKILL) }
                child.waitUntilExit()
            }
            try input.fileHandleForReading.close()
            try output.fileHandleForWriting.close()
            // The child consumes stdin to EOF before producing any output.
            guard send(png as Data, to: writer.fileDescriptor, until: deadline) else { return nil }
            try writer.close()
            guard let data = receive(from: reader.fileDescriptor, limit: outputLimit, until: deadline),
                  exited.wait(timeout: deadline) == .success,
                  child.terminationReason == .exit, child.terminationStatus == 0 else { return nil }
            let lines = try JSONDecoder().decode([WireLine].self, from: data)
            return lines.map { OCRLine(text: $0.text, box: $0.box) }
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    static func runChild(pass: VisionOCREngine.Pass) -> Int32 {
        #if arch(arm64)
        let deadline = DispatchTime.now() + budget
        guard prepare(STDIN_FILENO, writing: false), prepare(STDOUT_FILENO, writing: true),
              let data = receive(from: STDIN_FILENO, limit: inputLimit, until: deadline),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == "public.png",
              CGImageSourceGetCount(source) == 1,
              CGImageSourceGetStatus(source) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
              validSize(width, height),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
              image.width == width, image.height == height,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { return 1 }
        do {
            let lines = try VisionOCREngine.readLines(image, pass: pass)
            let result = try JSONEncoder().encode(lines.map { WireLine(text: $0.text, box: $0.box) })
            guard result.count <= outputLimit,
                  send(result, to: STDOUT_FILENO, until: deadline) else { return 1 }
            return 0
        } catch {
            return 1
        }
        #else
        return 1
        #endif
    }

    private static func validSize(_ width: Int, _ height: Int) -> Bool {
        width > 0 && height > 0 && width <= pixelLimit / height
    }

    private static func prepare(_ fd: Int32, writing: Bool) -> Bool {
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFIFO else { return false }
        let flags = fcntl(fd, F_GETFL)
        return flags >= 0 && fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0
            && (!writing || fcntl(fd, F_SETNOSIGPIPE, 1) == 0)
    }

    // Nonblocking descriptors keep partial transfers within the same deadline.
    private static func transfer(_ fd: Int32, event: Int16, until deadline: DispatchTime,
                                 _ operation: () -> Int) -> Int {
        var descriptor = pollfd(fd: fd, events: event, revents: 0)
        while true {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline.uptimeNanoseconds else { return -1 }
            let milliseconds = Int32((deadline.uptimeNanoseconds - now + 999_999) / 1_000_000)
            let ready = Darwin.poll(&descriptor, 1, milliseconds)
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0 else { return -1 }
            // A hangup can still have buffered bytes available to read.
            let count = operation()
            if count >= 0 { return count }
            if errno != EINTR && errno != EAGAIN { return -1 }
        }
    }

    private static func send(_ data: Data, to fd: Int32, until deadline: DispatchTime) -> Bool {
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Bool in
            guard let base = bytes.baseAddress else { return false }
            var offset = 0
            while offset < bytes.count {
                let count = transfer(fd, event: Int16(POLLOUT), until: deadline) {
                    Darwin.write(fd, base.advanced(by: offset), bytes.count - offset)
                }
                guard count > 0 else { return false }
                offset += count
            }
            return true
        }
    }

    private static func receive(from fd: Int32, limit: Int, until deadline: DispatchTime) -> Data? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = transfer(fd, event: Int16(POLLIN), until: deadline) {
                buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            }
            guard count >= 0, count <= limit - data.count else { return nil }
            if count == 0 { return data.isEmpty ? nil : data }
            data.append(buffer, count: count)
        }
    }
}
