import SwiftUI
import AVFoundation

final class Delegado: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        Descargas.comun.alAcabar = completionHandler
        Descargas.comun.arrancar()
    }
}

@main
struct BalooTVApp: App {
    @UIApplicationDelegateAdaptor(Delegado.self) private var delegado
    @StateObject private var almacen = Almacen()
    @AppStorage("bienvenida") private var bienvenida = false
    @AppStorage("apariencia") private var apariencia = "oscuro"
    @Environment(\.scenePhase) private var fase

    init() {
        URLCache.shared = URLCache(memoryCapacity: 40_000_000, diskCapacity: 300_000_000)
    }

    private var esquema: ColorScheme? { apariencia == "oscuro" ? .dark : apariencia == "claro" ? .light : nil }

    var body: some Scene {
        WindowGroup {
            Group {
                if bienvenida { Principal() } else { Bienvenida() }
            }
            .environmentObject(almacen)
            .environmentObject(Trakt.comun)
            .environmentObject(Descargas.comun)
            .preferredColorScheme(esquema)
            .tint(Tema.acento)
            .environment(\.locale, Locale(identifier: "es_ES"))
            .task {
                Trakt.comun.almacen = almacen
                Descargas.comun.almacen = almacen
                Descargas.comun.arrancar()
                await Trakt.comun.sincronizar()
            }
            .onChange(of: fase) { antes, ahora in
                if ahora == .background { almacen.guardar() }
                if ahora == .active && antes != .active && Trakt.comun.almacen != nil { Task { await Trakt.comun.sincronizar() } }
            }
        }
    }
}

struct Principal: View {
    var body: some View {
        TabView {
            Pestana { Inicio() }.tabItem { Label("Inicio", systemImage: "house.fill") }
            Pestana { CatalogoView() }.tabItem { Label("Catálogo", systemImage: "film") }
            Pestana { MiLista() }.tabItem { Label("Mi lista", systemImage: "bookmark.fill") }
            Pestana { Buscar() }.tabItem { Label("Buscar", systemImage: "magnifyingglass") }
            Pestana { DescargasView() }.tabItem { Label("Descargas", systemImage: "arrow.down.circle.fill") }
        }
    }
}

/// Cada pestaña, con su propia navegación hacia las fichas.
struct Pestana<Contenido: View>: View {
    @ViewBuilder let contenido: () -> Contenido

    var body: some View {
        NavigationStack {
            contenido()
                .navigationDestination(for: Titulo.self) { FichaView(titulo: $0) }
                .navigationDestination(for: VerTodo.self) { VerTodoView(que: $0) }
        }
    }
}

/// El primer arranque: TMDB, servicio, fuentes y Trakt. Se puede saltar y repetir desde Ajustes.
struct Bienvenida: View {
    @AppStorage("bienvenida") private var bienvenida = false
    @AppStorage("claveTMDB") private var clave = ""
    @State private var paso = 0

    private let titulos = ["Fichas en castellano", "Tu servicio", "Tus fuentes", "Trakt"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Paso \(paso + 1) de 4").font(.footnote).foregroundStyle(.secondary)
                    switch paso {
                    case 0: Text("BalooTV saca las carátulas y sinopsis de TMDB. Hace falta tu clave gratuita.")
                    case 1: Text("Si tus fuentes usan TorBox, Real-Debrid, Premiumize o AllDebrid, pega aquí tu clave. Si no, sigue.")
                    case 2: Text("BalooTV no trae contenido: reproduce lo que tú conectas. Pega la dirección de tus fuentes.")
                    default: Text("Opcional: con Trakt sigues donde lo dejaste, también en la tele.")
                    }
                }
                switch paso {
                case 0: BloqueTMDB()
                case 1: BloqueServicios()
                case 2: BloqueFuentes()
                default: BloqueTrakt()
                }
                Section {
                    Button(paso == 3 ? "Empezar" : "Siguiente") {
                        if paso == 3 { bienvenida = true } else { withAnimation { paso += 1 } }
                    }
                    .font(.headline)
                    .disabled(paso == 0 && clave.isEmpty)
                    if paso > 0 { Button("Atrás") { withAnimation { paso -= 1 } } }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Tema.fondo.ignoresSafeArea())
            .navigationTitle(titulos[paso])
        }
    }
}
