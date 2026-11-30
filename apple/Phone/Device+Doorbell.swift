import Foundation

// This iPhone's keyboards, for its doorbell, which they ring to wake xenon here.
extension Device {
    // Tells the doorbell which keyboards are this iPhone's, by their address
    // on the network, once both the pairings and the peers are known, and has
    // it listen.
    func tellDoorbell() {
        let paired = (control.controlling ?? []).filter(\.paired)
        var keyboards: [String: String] = [:]
        for row in paired {
            guard let ip = peers.first(where: { $0.name == row.device })?.ip else { return } // the peers haven't come yet
            keyboards[ip] = shownName(of: row.device)
        }
        guard !keyboards.isEmpty else { return } // also all there is before Go tells the pairings
        doorbell.keyboards = keyboards
        doorbell.start()
    }
}
