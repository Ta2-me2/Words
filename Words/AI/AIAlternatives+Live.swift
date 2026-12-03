import Foundation

extension AIAlternatives {
    /// The AIs, other than the one that failed, that could answer now. The API
    /// is among them only after its warning was agreed to: choosing it sends
    /// words away just as choosing it in Settings does.
    @MainActor
    static func live(besides engine: any AIEngine, installer: CompanionInstaller) -> [AIAlternative] {
        let connection = APIConnectionStore.live.load()
        let api = connection.flatMap { connection -> String? in
            let probe = APIEngine(connection: connection, keys: KeychainKeyStore.shared, transport: URLSessionTransport())
            return probe.readiness == .ready && APIAcknowledgement.live.isAcknowledged(connection)
                ? connection.serviceName : nil
        }
        return available(
            besides: engine.choice,
            appleReady: AppleEngine.currentReadiness == .ready,
            installedModels: LocalModel.all.filter { installer.isInstalled($0) },
            apiTitle: api
        )
    }
}
