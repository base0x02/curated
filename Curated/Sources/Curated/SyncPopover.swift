import AVKit
import SwiftUI

struct SyncPopover: View {
    private var model: AppModel { .shared }

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 12) {
            Text("Phone Sync").font(.headline)
            if !model.settings.syncEnabled {
                Text("Sync is off, so Curated isn't accepting any connections. Turn it on in Settings → Phone to copy your videos to your phone.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                SettingsLink { Text("Open Settings…") }
            } else {
                Toggle(isOn: $model.settings.syncDiscoverable) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Discoverable")
                        Text(model.settings.syncDiscoverable
                             ? "Phones on this network can find “\(model.syncServiceName)”. Only paired phones can sync."
                             : "Hidden from the network. Paired phones can still sync using the address below or over USB.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                Toggle(isOn: $model.usbSyncEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("USB Sync")
                        Text(usbStatus)
                            .font(.caption).foregroundStyle(model.usbSyncActive ? Color.red : Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                .disabled(AdbReverse.executable == nil)
                LabeledContent("Address") {
                    Text(addresses).textSelection(.enabled).monospacedDigit()
                }
                .font(.callout)
                Divider()
                PairingControl()
                Divider()
                SyncDeviceList()
            }
            if let error = model.syncError {
                Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(width: 320)
    }

    private var usbStatus: String { model.usbSyncStatus }
    private var addresses: String { syncAddresses }
}

extension AppModel {
    /// What USB sync is doing, for its toggle's caption.
    var usbSyncStatus: String {
        guard AdbReverse.executable != nil else { return "Needs adb from Android's platform tools, which isn't installed." }
        let forwarded = usbDevices.filter(\.forwarded).map(\.name)
        if !forwarded.isEmpty {
            return "Port \(AdbReverse.phonePort) is open on \(forwarded.formatted()) over USB. Only paired apps can sync."
        }
        guard usbSyncEnabled else { return "Off. Plugged-in phones can only sync over Wi-Fi." }
        if usbDevices.isEmpty { return "Plug in an Android phone with USB debugging on." }
        return "Couldn't open the port on \(usbDevices.map(\.name).formatted())."
    }
}

/// This Mac's sync addresses, one per line.
var syncAddresses: String {
    let list = SyncServer.localAddresses().map { "\($0):\(SyncServer.port)" }
    return list.isEmpty ? "Not connected to a network" : list.joined(separator: "\n")
}

/// "Pair a Phone…", or while pairing, the code to type on the phone and how long it lasts.
struct PairingControl: View {
    private var model: AppModel { .shared }

    var body: some View {
        if let code = model.pairingCode, let expires = model.pairingExpires {
            VStack(alignment: .leading, spacing: 6) {
                Text("Enter this code on your phone").font(.callout)
                Text("\(code.prefix(3)) \(code.dropFirst(3))")
                    .font(.system(size: 30, weight: .semibold, design: .monospaced))
                    .textSelection(.enabled)
                HStack {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text("Expires in \(formatClock(max(0, expires.timeIntervalSince(context.date))))")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Spacer()
                    Button("Cancel") { model.endPairing() }.controlSize(.small)
                }
            }
        } else {
            Button("Pair a Phone…") { model.startPairing() }
        }
    }
}

struct SyncDeviceList: View {
    private var model: AppModel { .shared }

    var body: some View {
        if model.syncDevices.isEmpty {
            Text("No phones paired yet.").font(.callout).foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(model.syncDevices) { device in
                    HStack {
                        Image(systemName: "smartphone")
                        VStack(alignment: .leading, spacing: 1) {
                            Text(device.name)
                            Text(device.lastSync.map { "Synced \($0.formatted(.relative(presentation: .named)))" } ?? "Never synced")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Unpair") { model.removeSyncDevice(device.id) }
                            .controlSize(.small)
                            .help("This phone will have to pair again before it can sync")
                    }
                }
            }
        }
    }
}
