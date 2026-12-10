import SwiftUI

@main
struct NtorqCompanionApp: App {
    @StateObject private var link = ScooterLink()

    var body: some Scene {
        WindowGroup {
            ConnectionView().environmentObject(link)
        }
    }
}
