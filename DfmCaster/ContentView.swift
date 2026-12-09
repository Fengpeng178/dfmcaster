import SwiftUI
import ReplayKit
import Darwin
import Network

struct ContentView: View {
    @State private var netState = "检测中…"
    @State private var netOk = false
    @State private var hint = ""

    var body: some View {
        VStack(spacing: 20) {
            Text("DfmCaster")
                .font(.largeTitle).bold()

            Text("屏幕采集端")
                .font(.subheadline)
                .foregroundColor(.secondary)

            Divider().padding(.horizontal, 30)

            // 关键：系统广播选择器，点它才能触发屏幕直播
            BroadcastPicker()
                .frame(width: 80, height: 80)
                .padding(.top, 4)

            Text("点上方圆钮 → 选「DfmCaster」→ 开始直播")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .padding(.horizontal, 24)

            HStack(spacing: 8) {
                Circle()
                    .fill(netOk ? Color.green : Color.orange)
                    .frame(width: 10, height: 10)
                Text(netState)
                    .font(.footnote)
                    .foregroundColor(netOk ? .green : .orange)
            }
            .padding(.top, 8)

            if !hint.isEmpty {
                Text(hint)
                    .font(.caption2)
                    .foregroundColor(.gray)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            Spacer()

            VStack(alignment: .leading, spacing: 6) {
                Text("使用步骤")
                    .font(.caption).bold()
                    .foregroundColor(.secondary)
                Text("1. 先开「个人热点」（设置里打开「最大兼容性」）")
                Text("2. 华为手机连这个热点")
                Text("3. 华为先开「投屏助手」点启动")
                Text("4. 回到这里点圆钮开始直播")
                Text("5. 切回游戏即可")
            }
            .font(.caption2)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .padding(.top, 30)
        .onAppear { probeNetwork() }
    }

    /// 向广播地址发一个 PING，逼系统弹「本地网络」授权框。
    /// 必须在主 App 里触发一次，扩展才能继承该权限。
    private func probeNetwork() {
        DispatchQueue.global(qos: .userInitiated).async {
            let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
            guard fd >= 0 else {
                DispatchQueue.main.async {
                    netState = "socket 创建失败"
                    netOk = false
                }
                return
            }

            var on: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &on, socklen_t(MemoryLayout<Int32>.size))

            var sent = 0
            for target in ["172.20.10.15", "172.20.10.255"] {
                var a = sockaddr_in()
                a.sin_family = sa_family_t(AF_INET)
                a.sin_port = UInt16(5001).bigEndian
                a.sin_addr.s_addr = inet_addr(target)

                let msg = Data("PING".utf8)
                msg.withUnsafeBytes { raw in
                    withUnsafePointer(to: &a) {
                        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                            let r = sendto(fd, raw.baseAddress, raw.count, 0, sa,
                                           socklen_t(MemoryLayout<sockaddr_in>.size))
                            if r > 0 { sent += 1 }
                        }
                    }
                }
            }
            close(fd)

            // 再取一次本机 Wi-Fi 地址做展示
            let ip = Self.wifiIP() ?? "无 Wi-Fi"

            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                netOk = sent > 0
                netState = sent > 0 ? "已就绪 · 本机 \(ip)" : "广播发送失败"
                if sent > 0 {
                    hint = "如果首次运行弹「本地网络」权限，请务必点「允许」，否则扩展发不出帧。"
                }
            }
        }
    }

    /// 取 en0 的 IPv4
    static func wifiIP() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var ptr = first
        while true {
            let ifa = ptr.pointee
            if ifa.ifa_addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: ifa.ifa_name)
                if name == "en0" {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    var addr = ifa.ifa_addr.pointee
                    let r = getnameinfo(&addr, socklen_t(addr.sa_len),
                                        &host, socklen_t(host.count),
                                        nil, 0, NI_NUMERICHOST)
                    if r == 0 {
                        return String(cString: host)
                    }
                }
            }
            guard let next = ifa.ifa_next else { break }
            ptr = next
        }
        return nil
    }
}

/// 包一层 RPSystemBroadcastPickerView
/// 注意：不设置 preferredExtension，让系统自动列出已安装的广播扩展。
/// 这样即使 Sideloadly 签名时改了 bundle id，扩展也能正常显示。
struct BroadcastPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let v = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 80, height: 80))
        v.showsMicrophoneButton = false
        if let subs = v.subviews.first?.subviews {
            for s in subs {
                if let b = s as? UIButton {
                    b.imageView?.tintColor = UIColor.systemGreen
                }
            }
        }
        return v
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}
