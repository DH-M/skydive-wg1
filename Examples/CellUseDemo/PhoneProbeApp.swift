import PhoneProbeCore
import SwiftUI
import UIKit

@main
struct PhoneProbeApp: App {
    init() {
        SessionActivity.clearPreviousSessions()
        PairWindow.shared.prepare()
        ContinuedWork.shared.prepareConfiguration()
    }
    var body: some Scene {
        WindowGroup { GlideHome() }
    }
}
