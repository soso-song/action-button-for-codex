import CryptoKit
import Foundation
import NIOCore
import NIOPosix
@preconcurrency import NIOSSH

enum LinkError: Error {
    /// Nothing was sent.
    case unreachable, wrongMac, notPaired
    /// The call may have reached the Mac.
    case interrupted, timedOut, invalid
}

/// One call to the Mac over SSH: connect, send, read the reply, hang up.
///
/// It talks only to the Mac whose host key it was built with, and signs in with the
/// iPhone's own key. It never repeats a call that may have arrived. The caller decides that.
struct MacLink: Sendable {
    private static let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
    let hosts: [String]
    let port: Int
    let user: String
    let hostKey: String

    init(hosts: [String], port: Int, user: String, hostKey: String) {
        self.hosts = hosts
        self.port = port
        self.user = user
        self.hostKey = hostKey
    }

    static func publicKey(of key: Curve25519.Signing.PrivateKey) -> String {
        String(openSSHPublicKey: NIOSSHPrivateKey(ed25519Key: key).publicKey)
    }

    /// Sends `header` and then `body`, and returns everything the Mac prints.
    func exchange(_ header: Data, body: Data?, key: Curve25519.Signing.PrivateKey, patience: Int64) async throws -> Data {
        for (index, host) in hosts.enumerated() {
            try Task.checkCancellation()
            let loop = Self.group.next()  // the other thread, because looking up one name holds up the next
            let last = index + 1 == hosts.count
            let login = try Login(hostKey: hostKey, user: user, key: key)
            let reply = FirstReply(loop)
            let bootstrap = ClientBootstrap(group: loop)
                // Move on quickly while another address is left to try.
                .connectTimeout(.seconds(last ? 6 : 2))
                .channelInitializer { channel in
                    channel.eventLoop.makeCompletedFuture {
                        let ssh = NIOSSHHandler(role: .client(.init(userAuthDelegate: login, serverAuthDelegate: login)),
                                                allocator: channel.allocator, inboundChildChannelInitializer: nil)
                        try channel.pipeline.syncOperations.addHandler(ssh)
                        try channel.pipeline.syncOperations.addHandler(Failures(reply))
                    }
                }
            let connection: Channel
            do {
                connection = try await bootstrap.connect(host: host, port: port).get()
            } catch {
                loop.execute { reply.finish(.failure(error)) }
                try Task.checkCancellation()
                if last { throw LinkError.unreachable }
                continue
            }
            let alarm = loop.scheduleTask(in: .seconds(patience)) {
                reply.finish(.failure(LinkError.timedOut))
                connection.close(promise: nil)
            }
            defer {
                alarm.cancel()
                connection.close(promise: nil)
            }
            try Task.checkCancellation()
            loop.execute {
                do {
                    let ssh = try connection.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
                    let opened = loop.makePromise(of: Channel.self)
                    opened.futureResult.whenFailure { reply.finish(.failure($0)) }
                    ssh.createChannel(opened) { child, kind in
                        child.eventLoop.makeCompletedFuture {
                            guard kind == .session else { throw LinkError.invalid }
                            try child.pipeline.syncOperations.addHandler(Call(header, body, reply))
                        }
                    }
                } catch { reply.finish(.failure(error)) }
            }
            return try await withTaskCancellationHandler {
                try await reply.promise.futureResult.get()
            } onCancel: {
                connection.close(promise: nil)
            }
        }
        throw LinkError.unreachable
    }
}

/// Checks the Mac's identity, then offers the iPhone's key exactly once.
private final class Login: NIOSSHClientUserAuthenticationDelegate, NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    private let expected: NIOSSHPublicKey
    private let user: String
    private var key: NIOSSHPrivateKey?

    init(hostKey: String, user: String, key: Curve25519.Signing.PrivateKey) throws {
        expected = try NIOSSHPublicKey(openSSHPublicKey: hostKey)
        self.user = user
        self.key = NIOSSHPrivateKey(ed25519Key: key)
    }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise promise: EventLoopPromise<Void>) {
        if hostKey == expected { promise.succeed(()) } else { promise.fail(LinkError.wrongMac) }
    }

    func nextAuthenticationType(availableMethods: NIOSSHAvailableUserAuthenticationMethods,
                                nextChallengePromise promise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>) {
        guard availableMethods.contains(.publicKey), let key else { promise.fail(LinkError.notPaired); return }
        self.key = nil
        promise.succeed(.init(username: user, serviceName: "", offer: .privateKey(.init(privateKey: key))))
    }
}

/// Only the first result counts, so a late hang-up cannot answer twice. Used only on the connection's event loop.
private final class FirstReply: @unchecked Sendable {
    let promise: EventLoopPromise<Data>
    private var done = false
    init(_ loop: EventLoop) { promise = loop.makePromise(of: Data.self) }

    func finish(_ result: Result<Data, Error>) {
        guard !done else { return }
        done = true
        promise.completeWith(result)
    }
}

private final class Failures: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    private let reply: FirstReply
    init(_ reply: FirstReply) { self.reply = reply }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        reply.finish(.failure(error))
        context.close(promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        reply.finish(.failure(LinkError.interrupted))
        context.fireChannelInactive()
    }
}

private final class Call: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = SSHChannelData
    typealias OutboundOut = SSHChannelData
    private static let piece = 256 * 1024
    private static let limit = 4 * 1024 * 1024
    private let header: Data
    private let body: Data?
    private let reply: FirstReply
    private var received = Data()
    private var status: Int?

    init(_ header: Data, _ body: Data?, _ reply: FirstReply) {
        self.header = header
        self.body = body
        self.reply = reply
    }

    func channelActive(context: ChannelHandlerContext) {
        // The Mac ignores this name except to check it. It runs only its own service.
        context.triggerUserOutboundEvent(SSHChannelRequestEvent.ExecRequest(command: "phone", wantReply: false), promise: nil)
        let channel = context.channel
        func write(_ bytes: Data) -> EventLoopFuture<Void> {
            var buffer = channel.allocator.buffer(capacity: bytes.count)
            buffer.writeBytes(bytes)
            return channel.writeAndFlush(SSHChannelData(type: .channel, data: .byteBuffer(buffer)))
        }
        var written = write(header)
        // A long recording goes out in pieces, so only one of them is copied into memory at a time.
        if let body {
            for start in stride(from: 0, to: body.count, by: Self.piece) {
                written = written.flatMap { write(body[start..<min(body.count, start + Self.piece)]) }
            }
        }
        written.whenComplete { [reply] result in
            switch result {
            case .success: channel.close(mode: .output, promise: nil)
            case .failure(let error): reply.finish(.failure(error))
            }
        }
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let frame = unwrapInboundIn(data)
        guard frame.type == .channel, case .byteBuffer(let bytes) = frame.data else { return }
        guard received.count + bytes.readableBytes <= Self.limit else {
            reply.finish(.failure(LinkError.invalid))
            return
        }
        received.append(contentsOf: bytes.readableBytesView)
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if let event = event as? SSHChannelRequestEvent.ExitStatus { status = Int(event.exitStatus) }
        context.fireUserInboundEventTriggered(event)
    }

    func channelInactive(context: ChannelHandlerContext) {
        reply.finish(status == 0 && !received.isEmpty ? .success(received) : .failure(LinkError.interrupted))
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        reply.finish(.failure(error))
        context.close(promise: nil)
    }
}
