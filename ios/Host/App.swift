import SwiftUI
import CoreBluetooth

private final class Access: NSObject, ObservableObject, CBCentralManagerDelegate {
    @Published var status = "未確認"
    private var manager: CBCentralManager?
    func request() {
        if let m = manager { centralManagerDidUpdateState(m) }
        else { manager = CBCentralManager(delegate:self,queue:.main) }
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: status = "Bluetooth は利用可能です"
        case .poweredOff: status = "Bluetooth がオフです"
        case .unauthorized: status = "設定で Bluetooth の許可を確認してください"
        case .unsupported: status = "この端末は非対応です"
        default: status = "確認中"
        }
    }
}

@main
struct FlightApp: App {
    @StateObject private var access = Access()
    @State private var lab = false
    @State private var leave = false
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            Group {
                if lab {
                    VStack(spacing: 0) {
                        HStack {
                            Text("GFlight BLE").font(.headline)
                            Spacer()
                            Text("試験用 · 飛行不可").font(.caption).foregroundStyle(.secondary)
                            Button("閉じる") { leave = true }.padding(.leading,8)
                        }.padding(.horizontal).frame(minHeight:44)
                        Divider()
                        LabView()
                    }
                    .alert("実験画面を閉じますか？", isPresented:$leave) {
                        Button("戻る", role:.cancel) {}
                        Button("終了", role:.destructive) {
                            Radio.shared.clear("画面終了")
                            lab = false
                        }
                    } message: {
                        Text("機体の停止とデータの保存を確認してください。接続を解除し、未保存の記録を破棄します。")
                    }
                } else {
                    NavigationStack {
                        List {
                            Section("共通の実験画面") {
                                Button("GRAVITY FLIGHT を開く") { lab = true }
                                Text("iPhone・iPad の Chrome からもこの画面を起動できます。計測専用が初期設定です。プロペラを外して試験し、飛行には使わないでください。")
                            }
                            Section("Bluetooth") {
                                Button("利用を確認する") { access.request() }
                                Text(access.status)
                            }
                            Section("Safari で直接使う場合") {
                                Text("設定 → アプリ → Safari → 機能拡張で GFlight BLE を有効にします。他の Bluetooth 拡張をオフにし、scd-ku.github.io だけを許可してください。")
                                Text("Safari の通常タブで次の URL を開いてください。")
                                Text("https://scd-ku.github.io/gflight/").textSelection(.enabled)
                            }
                        }.navigationTitle("GFlight BLE")
                    }
                }
            }
            .onOpenURL { url in
                // No URL can set experiment parameters, choose a device, or start a scan.
                guard url.absoluteString == "scdkugflightble://lab" else { return }
                lab = true
            }
            .onChange(of: phase) { _, state in
                if state == .background { Radio.shared.clear("バックグラウンド移行") }
            }
        }
    }
}
