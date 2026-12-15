import SwiftUI
import WidgetKit
import BunnSDK

/// The pairing as Settings shows it. Bunnshare, Bunnbasket, Bunnplanner and Bunnclock all use the one `Pairing`, so changing it here changes it for all.
@MainActor @Observable final class PartnerModel {
    static let shared = PartnerModel()
    private(set) var code = Pairing.code
    var name = Pairing.myName { didSet { if name != Pairing.myName { Pairing.myName = name } } }
    var typed = ""
    private(set) var error: String?
    private(set) var busy = false
    private(set) var justCreated = false

    init() {
        NotificationCenter.default.addObserver(forName: Pairing.changed, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PartnerModel.shared.reload() }
        }
    }

    /// Pairing.partnerName comes from the partner's last photo, so it is read when asked, not stored.
    var partnerName: String? { Pairing.partnerName }
    /// "a" made the code, "b" typed it in.
    var madeIt: Bool { Pairing.me == "a" }

    private func reload() {
        code = Pairing.code
        if name != Pairing.myName { name = Pairing.myName }
        if code == nil { justCreated = false }
        WidgetCenter.shared.reloadAllTimelines()   // widgets read the pairing file
    }

    func create() async { await connect(Pairing.newCode(), me: "a") }

    func join() async {
        guard let c = Pairing.normalize(typed) else { error = "Codes are 10 letters and numbers, like K7QM4-ZP2RX."; return }
        await connect(c, me: "b")
    }

    private func connect(_ c: String, me: String) async {
        busy = true; error = nil
        defer { busy = false }
        error = await Pairing.connect(code: c, me: me)
        if error == nil { justCreated = me == "a"; typed = "" }
    }

    func disconnect() { Pairing.clear() }
}
