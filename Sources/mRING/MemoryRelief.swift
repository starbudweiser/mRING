import Foundation

/// mRING reste ouvert en permanence pour la roue : après usage, il rend ce qu'il a pris.
/// Une minute après la dernière conversion ou la fermeture de la roue (si plus rien ne tourne) : caches CoreImage vidés,
/// modèle de détourage déchargé (rechargé à la demande), pages libres rendues au système.
@MainActor
enum MemoryRelief {
    private static var pending: DispatchWorkItem?
    static let delay: TimeInterval = 60

    static func schedule() {
        pending?.cancel()
        let work = DispatchWorkItem {
            MainActor.assumeIsolated {
                pending = nil
                guard AppStore.shared.activeConversions == 0 else { schedule(); return }
                ConversionEngine.shared.releaseCaches()
                BackgroundRemover.shared.releaseModel()
                malloc_zone_pressure_relief(nil, 0)
            }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}
