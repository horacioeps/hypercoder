import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Settings → iPhone and iPad.
struct PhoneSettings: View {
    @State private var copied = false

    var body: some View {
        @Bindable var server = PhoneServer.shared
        Section("iPhone and iPad") {
            Toggle("Let your iPhone and iPad use the sessions of this Mac", isOn: $server.isOn)
            Text("With the Hypercoder app on them. What travels is encrypted from it to this Mac, with a key of its own for each device. The Mac has to be on and awake.")
                .font(.caption).foregroundStyle(.secondary)
            if server.isOn {
                ForEach(server.phones.filter { !$0.isPending }) { p in
                    HStack {
                        Image(systemName: p.name.localizedCaseInsensitiveContains("ipad") ? "ipad" : "iphone").foregroundStyle(.secondary)
                        Text(verbatim: p.name)
                        if server.connected.contains(p.id) { Text("connected").font(.caption).foregroundStyle(.green) }
                        Spacer()
                        Button("Remove") { server.remove(p) }.controlSize(.small)
                    }
                }
                if let pairing = server.pairing {
                    HStack(alignment: .top, spacing: 16) {
                        if let i = Self.qr(pairing.code) {
                            Image(nsImage: i).interpolation(.none).resizable().frame(width: 210, height: 210)
                                .padding(8).background(RoundedRectangle(cornerRadius: 8).fill(.white))
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Scan it with the Hypercoder app on the iPhone or iPad.")
                            Text("It works once, for 10 minutes. Whoever has this code can use your sessions: don’t share it.")
                                .font(.caption).foregroundStyle(.secondary)
                            Button(copied ? "Copied" : "Copy the code") { Self.copy(pairing.code); copied = true }.controlSize(.small)
                            Button("Cancel") { server.cancelPairing() }.controlSize(.small)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .onChange(of: pairing) { copied = false }
                } else {
                    Button("Add an iPhone or iPad…") { server.pair() }
                }
                if let p = server.problem { Label { Text(verbatim: p) } icon: { Image(systemName: "exclamationmark.triangle") }.font(.caption).foregroundStyle(.orange) }
                PhoneAway()
            }
        }
        .onDisappear { server.cancelPairing() }
    }

    static func qr(_ text: String) -> NSImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "L"
        guard let o = f.outputImage, let i = CIContext().createCGImage(o, from: o.extent) else { return nil }
        return NSImage(cgImage: i, size: o.extent.size)
    }

    /// Clipboard managers leave out what is marked as concealed.
    private static func copy(_ code: String) {
        let b = NSPasteboard.general
        b.clearContents()
        b.setString(code, forType: .string)
        b.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
    }
}

/// Using it out of home: through a server of yours, or with Tailscale.
private struct PhoneAway: View {
    @State private var server = PhoneTunnel.shared.server
    @State private var copied = false

    var body: some View {
        @Bindable var tunnel = PhoneTunnel.shared
        TextField("Server for when you are away from home, as after ssh (optional)", text: $server)
            .onSubmit { tunnel.server = server.trimmingCharacters(in: .whitespaces) }
        if !tunnel.server.isEmpty {
            HStack(spacing: 6) {
                switch tunnel.status {
                case .off: Text("It connects once there is a device.").foregroundStyle(.secondary)
                case .connecting: ProgressView().controlSize(.small); Text("Connecting…").foregroundStyle(.secondary)
                case .ready: Circle().fill(.green).frame(width: 7, height: 7); Text("Connected with the server").foregroundStyle(.secondary)
                case .failed(let why): Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange); Text(verbatim: why).foregroundStyle(.secondary).textSelection(.enabled)
                }
                Spacer()
                Button(copied ? "Copied" : "Copy the line for the server") {
                    guard let k = PhoneTunnel.publicKey() else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(PhoneRelay.line(publicKey: k), forType: .string)
                    copied = true
                }
                .controlSize(.small)
            }
            .font(.caption)
        }
        Text(PhoneServer.addresses().contains(where: PhoneRules.isTailscale)
             ? "Tailscale is on: it also works away from home."
             : "On the network of this Mac it needs nothing else. Away from home it goes through that server, which can’t read what passes: add the line to its ~/.ssh/authorized_keys and open the port \(String(PhoneLink.defaultPort)) in its firewall. With Tailscale on both you don’t need a server.")
            .font(.caption).foregroundStyle(.secondary)
        Toggle("Keep this Mac awake while it is plugged in", isOn: $tunnel.staysAwake)
        Text("Without it, an idle Mac goes to sleep and can’t be reached. The screen still turns off. With the lid closed and no display connected it sleeps anyway.").font(.caption).foregroundStyle(.secondary)
    }
}
