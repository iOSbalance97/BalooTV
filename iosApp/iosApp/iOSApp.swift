import SwiftUI
import ComposeApp

@main
struct iOSApp: App {
    @UIApplicationDelegateAdaptor(OrientationLockAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    // ViewBox usa su propio esquema para no abrir Nuvio; por dentro, los enlaces siguen siendo nuvio://.
                    var texto = url.absoluteString
                    if texto.lowercased().hasPrefix("viewbox://") && !texto.lowercased().hasPrefix("viewbox://auth/") {
                        texto = "nuvio://" + texto.dropFirst("viewbox://".count)
                    }
                    AppUrlBridgeKt.handleAppUrl(url: texto)
                }
        }
    }
}
