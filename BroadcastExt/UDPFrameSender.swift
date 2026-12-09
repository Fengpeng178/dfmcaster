import Foundation
import Darwin

/// UDP 分片发送器。
/// 协议：'D','R' + u32 frameId + u16 total + u16 index + payload(<=1380)，全大端。
/// 走广播，对端不需要知道自己的 IP。
final class UDPFrameSender {

    /// iPhone 热点网段固定 172.20.10.0/28，广播地址 .15
    /// /24 广播 .255 作为兜底（部分路由器/安卓实现只认这个）
    private let targets: [String] = ["172.20.10.15", "172.20.10.255"]
    private let port: UInt16 = 5001

    private var sock: Int32 = -1
    private var addrs: [sockaddr_in] = []
    private var frameId: UInt32 = 0
    private let queue = DispatchQueue(label: "dfm.udp.send", qos: .userInteractive)

    private var sentFrames = 0
    private var failedSends = 0

    func start() {
        guard sock < 0 else { return }

        sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard sock >= 0 else { return }

        var on: Int32 = 1
        setsockopt(sock, SOL_SOCKET, SO_BROADCAST, &on, socklen_t(MemoryLayout<Int32>.size))

        // 大缓冲，热点带宽有限但瞬时突发需要吸收
        var snd: Int32 = 768 * 1024
        setsockopt(sock, SOL_SOCKET, SO_SNDBUF, &snd, socklen_t(MemoryLayout<Int32>.size))

        addrs.removeAll()
        for t in targets {
            var a = sockaddr_in()
            a.sin_family = sa_family_t(AF_INET)
            a.sin_port = port.bigEndian
            a.sin_addr.s_addr = inet_addr(t)
            if a.sin_addr.s_addr != INADDR_NONE {
                addrs.append(a)
            }
        }
    }

    func stop() {
        if sock >= 0 {
            close(sock)
            sock = -1
        }
        addrs.removeAll()
    }

    func send(_ data: Data) {
        guard sock >= 0, !addrs.isEmpty, !data.isEmpty else { return }

        let chunk = 1380
        let total = (data.count + chunk - 1) / chunk
        guard total > 0, total <= 512 else { return }

        frameId &+= 1
        let fid = frameId
        let totalU = UInt16(total)

        queue.async { [weak self] in
            guard let self = self, self.sock >= 0 else { return }

            data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }

                for i in 0..<total {
                    let s = i * chunk
                    let e = min(s + chunk, data.count)
                    let n = e - s

                    var pkt = [UInt8](repeating: 0, count: 10 + n)
                    pkt[0] = 0x44                                  // 'D'
                    pkt[1] = 0x52                                  // 'R'
                    pkt[2] = UInt8((fid >> 24) & 0xFF)
                    pkt[3] = UInt8((fid >> 16) & 0xFF)
                    pkt[4] = UInt8((fid >> 8) & 0xFF)
                    pkt[5] = UInt8(fid & 0xFF)
                    pkt[6] = UInt8((totalU >> 8) & 0xFF)
                    pkt[7] = UInt8(totalU & 0xFF)
                    pkt[8] = UInt8((UInt16(i) >> 8) & 0xFF)
                    pkt[9] = UInt8(UInt16(i) & 0xFF)

                    pkt.withUnsafeMutableBufferPointer { dst in
                        memcpy(dst.baseAddress! + 10, base + s, n)
                    }

                    pkt.withUnsafeBytes { p in
                        for var a in self.addrs {
                            withUnsafePointer(to: &a) {
                                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                                    let r = sendto(self.sock, p.baseAddress, p.count, 0, sa,
                                                   socklen_t(MemoryLayout<sockaddr_in>.size))
                                    if r <= 0 { self.failedSends += 1 }
                                }
                            }
                        }
                    }
                }
            }
            self.sentFrames += 1
        }
    }

    func stats() -> (Int, Int) {
        return (sentFrames, failedSends)
    }
}
