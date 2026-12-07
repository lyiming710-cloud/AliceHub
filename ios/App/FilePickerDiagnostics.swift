import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Read only our own signed executable and provisioning profile. No private APIs,
/// credential export, network requests, or changes to the signing identity.
struct FilePickerIdentity {
    let bundleID: String
    let signedAppID: String?
    let profileAppID: String?

    static func current(bundle: Bundle = .main) -> Self {
        let signed = bundle.executableURL.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
            .flatMap(signedApplicationIdentifier)
        let profile = bundle.url(forResource: "embedded", withExtension: "mobileprovision")
            .flatMap { try? Data(contentsOf: $0) }.flatMap(profileApplicationIdentifier)
        return Self(bundleID: bundle.bundleIdentifier ?? "(unknown)",
                    signedAppID: suffix(signed), profileAppID: suffix(profile))
    }

    private static func suffix(_ value: String?) -> String? {
        guard let value, let dot = value.firstIndex(of: ".") else { return nil }
        return String(value[value.index(after: dot)...])
    }

    var finding: String {
        if let signedAppID, signedAppID != bundleID {
            return "签名中的 App ID 与 Bundle ID 不一致，可能导致系统文件授权失败。请用匹配的描述文件重新签名；修改 Bundle ID 前先备份。"
        }
        if let profileAppID {
            let matches = profileAppID == "*" || profileAppID == bundleID ||
                (profileAppID.hasSuffix(".*") && bundleID.hasPrefix(String(profileAppID.dropLast())))
            if !matches {
                return "描述文件 App ID 与 Bundle ID 不匹配。请检查全能签中的签名配置。"
            }
        }
        if signedAppID == nil {
            return "无法读取签名 XML 权限（可能为 DER-only 或其他格式）。无法仅凭描述文件确认实际签名身份。"
        }
        return "可读的签名 App ID 与 Bundle ID 一致；仍需实测系统授权和安装流程。"
    }

    private static func plist(_ data: Data) -> [String: Any]? {
        (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
    }

    static func profileApplicationIdentifier(_ data: Data) -> String? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.count) else { return nil }
        return (plist(data.subdata(in: start.lowerBound..<end.upperBound))?["Entitlements"] as? [String: Any])?["application-identifier"] as? String
    }

    /// Thin little-endian 64-bit Mach-O (the device build is arm64), LC_CODE_SIGNATURE,
    /// embedded signature SuperBlob, CSSLOT_ENTITLEMENTS (XML). DER-only and
    /// unknown formats deliberately return nil; this is not signature verification.
    static func signedApplicationIdentifier(_ data: Data) -> String? {
        func u32(_ offset: Int, little: Bool = false) -> Int? {
            guard offset >= 0, offset <= data.count - 4 else { return nil }
            let bytes = (0..<4).map { Int(data[offset + $0]) }
            if little { return bytes[0] | bytes[1] << 8 | bytes[2] << 16 | bytes[3] << 24 }
            return bytes[0] << 24 | bytes[1] << 16 | bytes[2] << 8 | bytes[3]
        }
        guard u32(0, little: true) == 0xfeedfacf,
              let count = u32(16, little: true), count <= 4096,
              let commandBytes = u32(20, little: true), commandBytes <= data.count - 32 else { return nil }
        let endCommands = 32 + commandBytes
        var cursor = 32
        for _ in 0..<count {
            guard cursor <= endCommands - 8,
                  let command = u32(cursor, little: true),
                  let size = u32(cursor + 4, little: true),
                  size >= 8, size <= endCommands - cursor else { return nil }
            if command == 0x1d {
                guard size >= 16, let offset = u32(cursor + 8, little: true),
                      let length = u32(cursor + 12, little: true),
                      length >= 12, offset <= data.count - length,
                      u32(offset) == 0xfade0cc0,
                      let blobLength = u32(offset + 4), blobLength >= 12, blobLength <= length,
                      let slots = u32(offset + 8), slots <= (blobLength - 12) / 8 else { return nil }
                for i in 0..<slots {
                    let entry = offset + 12 + i * 8
                    guard u32(entry) == 5 else { continue }
                    guard let relative = u32(entry + 4), relative <= blobLength - 8 else { return nil }
                    let start = offset + relative
                    guard u32(start) == 0xfade7171, let slotSize = u32(start + 4),
                          slotSize >= 8, slotSize <= blobLength - relative else { return nil }
                    return plist(data.subdata(in: start + 8..<start + slotSize))?["application-identifier"] as? String
                }
                return nil
            }
            cursor += size
        }
        return nil
    }
}

struct FilePickerDiagnosticsView: View {
    private enum Probe: String, CaseIterable, Identifiable {
        case folder, file, zip
        var id: String { rawValue }
        var title: String {
            switch self {
            case .folder: return "文件夹 · 原位置打开"
            case .file: return "普通文件 · 原位置打开"
            case .zip: return "ZIP 文件 · 复制导入"
            }
        }
        var contentTypes: [UTType] {
            switch self {
            case .folder: return [.folder]
            case .file: return [.data]
            case .zip: return [.zip]
            }
        }
        var asCopy: Bool { self == .zip }
    }

    @State private var identity: FilePickerIdentity?
    @State private var request: Probe?
    @State private var pending: Probe?
    @State private var results: [Probe: String] = [:]

    var body: some View {
        List {
            Section("签名身份") {
                if let identity {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: "Bundle ID: " + identity.bundleID)
                        Text(verbatim: "签名 App ID: " + (identity.signedAppID ?? "无法读取"))
                        Text(verbatim: "描述文件 App ID: " + (identity.profileAppID ?? "无法读取"))
                        Text(verbatim: identity.finding).foregroundColor(.secondary)
                    }.font(.footnote).textSelection(.enabled)
                } else {
                    Text("正在检查签名身份…")
                }
            }
            Section {
                ForEach(Probe.allCases) { probe in
                    Button {
                        pending = probe
                        results[probe] = "已打开选择器，等待系统回调"
                        request = probe
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: probe.title)
                            Text(verbatim: results[probe] ?? "尚未测试")
                                .font(.footnote).foregroundColor(.secondary)
                        }
                    }
                }
            } header: {
                Text("三组对照测试")
            } footer: {
                Text("请选择无重要数据的小文件或文件夹。若点击打开无反应，请手动取消后返回查看结果。复制模式可以用于导入文件，但不能替代外部文件夹的长期同步授权。测试不会修改游戏或存档。")
            }
        }
        .navigationTitle("文件选择器诊断")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if identity == nil { identity = FilePickerIdentity.current() }
        }
        .sheet(item: $request, onDismiss: {
            if let probe = pending {
                results[probe] = "选择器已关闭，未收到选择回调"
                pending = nil
            }
        }) { probe in
            FolderPicker(contentTypes: probe.contentTypes, asCopy: probe.asCopy, cancelled: {
                results[probe] = "已收到取消回调（未选中文件）"
                pending = nil
                request = nil
            }) { url in
                let granted = url.startAccessingSecurityScopedResource()
                let readable = FileManager.default.isReadableFile(atPath: url.path)
                if granted { url.stopAccessingSecurityScopedResource() }
                results[probe] = "已收到选择回调 · 可读: \(readable ? "是" : "否") · 安全作用域: \(granted ? "是" : "否")"
                pending = nil
                request = nil
            }
        }
    }
}
