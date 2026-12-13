import Foundation
import Network
import Observation

public struct DiscoveredLedgerDevice: Identifiable, Equatable, Sendable {
    public var id: String { "\(name)|\(urlString)" }
    public let name: String
    public let urlString: String
}

/// Zero-config Bonjour browser (`_ledger._tcp`) that automatically discovers iPhones
/// running Wi-Fi sync on the same local network without manual IP/port entry.
@MainActor
@Observable
public final class BonjourSyncBrowser {
    public private(set) var devices: [DiscoveredLedgerDevice] = []
    public private(set) var isScanning = false

    private var browser: NWBrowser?
    private let queue = DispatchQueue(label: "ledger.bonjour.browser")

    public init() {}

    public func start() {
        stop()
        let descriptor = NWBrowser.Descriptor.bonjourWithTXTRecord(type: "_ledger._tcp", domain: nil)
        let params = NWParameters()
        params.includePeerToPeer = true
        let browser = NWBrowser(for: descriptor, using: params)
        self.browser = browser
        self.isScanning = true

        browser.browseResultsChangedHandler = { [weak self] results, _ in
            var found: [DiscoveredLedgerDevice] = []
            for result in results {
                if case .bonjour(let txt) = result.metadata,
                   let url = txt["url"], !url.isEmpty {
                    let device = txt["device"] ?? Self.endpointName(result.endpoint)
                    let item = DiscoveredLedgerDevice(name: device.isEmpty ? "iPhone" : device, urlString: url)
                    if !found.contains(where: { $0.urlString == item.urlString }) {
                        found.append(item)
                    }
                }
            }
            let sorted = found.sorted { $0.name < $1.name }
            Task { @MainActor [weak self] in
                self?.devices = sorted
            }
        }

        browser.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                if case .cancelled = state {
                    self?.isScanning = false
                }
            }
        }

        browser.start(queue: queue)
    }

    public func stop() {
        browser?.cancel()
        browser = nil
        isScanning = false
        devices = []
    }

    private nonisolated static func endpointName(_ endpoint: NWEndpoint) -> String {
        if case .service(let name, _, _, _) = endpoint {
            return name
        }
        return "iPhone"
    }
}
