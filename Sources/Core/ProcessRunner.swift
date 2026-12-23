import Darwin
import Foundation

enum ProcessEvent: Sendable, Equatable {
    case output(Data)
    case exit(code: Int32, stderr: String, timedOut: Bool)
}

/// Runs one command in its own process group and streams its output.
///
/// `posix_spawn` is used instead of `Foundation.Process` for two reasons: stopping must also
/// reach processes the tool started itself, and no file descriptor of one provider may leak
/// into another, which would keep pipes open after a tool has finished.
final class RunningProcess: @unchecked Sendable {
    private static let all = Registry()

    private let pid: pid_t
    private let lock = NSLock()
    private var exited = false
    private var stopRequested = false
    private var timedOut = false
    private var lastActivity = Date()
    private var errorTail = Data()

    /// Stops everything that is still running, for when the app quits.
    static func stopAll() { all.current.forEach { $0.signalGroup(SIGTERM) } }

    static func stream(_ invocation: Invocation, idleTimeout: TimeInterval) -> AsyncThrowingStream<ProcessEvent, Error> {
        AsyncThrowingStream { continuation in
            do {
                let process = try RunningProcess(invocation, idleTimeout: idleTimeout, continuation: continuation)
                continuation.onTermination = { _ in process.stop() }
            } catch {
                continuation.finish(throwing: error)
            }
        }
    }

    private init(_ invocation: Invocation, idleTimeout: TimeInterval,
                 continuation: AsyncThrowingStream<ProcessEvent, Error>.Continuation) throws {
        var input: [Int32] = [-1, -1], output: [Int32] = [-1, -1], errors: [Int32] = [-1, -1]
        func closeAll() { for fd in input + output + errors where fd >= 0 { close(fd) } }
        guard pipe(&input) == 0, pipe(&output) == 0, pipe(&errors) == 0 else {
            closeAll()
            throw Self.launchError(errno)
        }
        for fd in input + output + errors { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, input[0], 0)
        posix_spawn_file_actions_adddup2(&actions, output[1], 1)
        posix_spawn_file_actions_adddup2(&actions, errors[1], 2)
        posix_spawn_file_actions_addchdir(&actions, invocation.workingDirectory.path)

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        var noSignals = sigset_t(), allSignals = sigset_t()
        sigemptyset(&noSignals)
        sigfillset(&allSignals)
        posix_spawnattr_setsigmask(&attributes, &noSignals)
        posix_spawnattr_setsigdefault(&attributes, &allSignals)
        posix_spawnattr_setpgroup(&attributes, 0)
        posix_spawnattr_setflags(&attributes, Int16(
            POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))

        var argv = ([invocation.executable.path] + invocation.arguments).map { strdup($0) } + [nil]
        var envp = invocation.environment.sorted { $0.key < $1.key }.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { (argv + envp).forEach { free($0) } }

        var child: pid_t = 0
        let result = posix_spawn(&child, invocation.executable.path, &actions, &attributes, &argv, &envp)
        guard result == 0 else {
            closeAll()
            throw Self.launchError(result)
        }
        pid = child
        let process = child
        close(input[0]); close(output[1]); close(errors[1])
        let (stdinFD, stdoutFD, stderrFD) = (input[1], output[0], errors[0])
        Self.all.add(self)

        let readers = DispatchGroup()
        Self.thread("write") {
            // Without this, a tool that exits early would end the whole app with SIGPIPE.
            _ = fcntl(stdinFD, F_SETNOSIGPIPE, 1)
            invocation.stdin.withUnsafeBytes { bytes in
                var offset = 0
                while offset < bytes.count {
                    let count = Darwin.write(stdinFD, bytes.baseAddress! + offset, bytes.count - offset)
                    if count < 0 && errno == EINTR { continue }
                    if count <= 0 { break }
                    offset += count
                }
            }
            close(stdinFD)
        }
        readers.enter()
        Self.thread("output") { [self] in
            Self.read(stdoutFD) { data in
                lock.withLock { lastActivity = Date() }
                continuation.yield(.output(data))
            }
            readers.leave()
        }
        readers.enter()
        Self.thread("errors") { [self] in
            Self.read(stderrFD) { data in
                lock.withLock {
                    lastActivity = Date()
                    errorTail = (errorTail + data).suffix(8192)
                }
            }
            readers.leave()
        }
        Self.thread("wait") { [self] in
            // WNOWAIT leaves the process in place until the lock is held, so a signal can never
            // reach an unrelated process that was given the same ID.
            var info = siginfo_t()
            while waitid(P_PID, id_t(process), &info, WEXITED | WNOWAIT) != 0 && errno == EINTR {}
            var status: Int32 = 0
            // Something the tool left behind may still hold its output open.
            if readers.wait(timeout: .now() + 1) == .timedOut {
                signalGroup(SIGKILL)
                _ = readers.wait(timeout: .now() + 1)
            }
            let (stderr, timedOut) = lock.withLock {
                exited = true
                while waitpid(process, &status, 0) < 0 && errno == EINTR {}
                return (String(decoding: errorTail, as: UTF8.self), self.timedOut)
            }
            Self.all.remove(self)
            let code = status & 0x7F == 0 ? (status >> 8) & 0xFF : 128 + (status & 0x7F)
            continuation.yield(.exit(code: code, stderr: stderr, timedOut: timedOut))
            continuation.finish()
        }
        watchForSilence(limit: idleTimeout)
    }

    /// Asks the whole group to stop, then insists two seconds later.
    func stop() {
        let first = lock.withLock {
            defer { stopRequested = true }
            return !stopRequested && !exited
        }
        guard first else { return }
        signalGroup(SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { self.signalGroup(SIGKILL) }
    }

    private func signalGroup(_ signal: Int32) {
        lock.withLock { if !exited { kill(-pid, signal) } }
    }

    private func watchForSilence(limit: TimeInterval) {
        DispatchQueue.global().asyncAfter(deadline: .now() + min(1, limit / 2)) { [weak self] in
            guard let self else { return }
            let silent = lock.withLock { () -> Bool? in
                if exited || stopRequested { return nil }
                guard Date().timeIntervalSince(lastActivity) > limit else { return false }
                timedOut = true
                return true
            }
            switch silent {
            case true: stop()
            case false: watchForSilence(limit: limit)
            default: break
            }
        }
    }

    private static func read(_ fd: Int32, _ body: (Data) -> Void) {
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            if count <= 0 { break }
            body(Data(buffer[0..<count]))
        }
        close(fd)
    }

    private static func thread(_ name: String, _ body: @escaping @Sendable () -> Void) {
        let thread = Thread(block: body)
        thread.name = "provider-\(name)"
        thread.start()
    }

    private static func launchError(_ code: Int32) -> ProviderFailure {
        ProviderFailure(kind: .failed, message: "The command couldn't be started: \(String(cString: strerror(code))).",
                        advice: "Check the command in Settings.", action: .openSettings)
    }

    private final class Registry: @unchecked Sendable {
        private let lock = NSLock()
        private var processes: [ObjectIdentifier: RunningProcess] = [:]
        var current: [RunningProcess] { lock.withLock { Array(processes.values) } }
        func add(_ process: RunningProcess) { lock.withLock { processes[ObjectIdentifier(process)] = process } }
        func remove(_ process: RunningProcess) { _ = lock.withLock { processes.removeValue(forKey: ObjectIdentifier(process)) } }
    }
}
