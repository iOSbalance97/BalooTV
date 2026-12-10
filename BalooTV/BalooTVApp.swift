import SwiftUI
import AVFoundation

@main
struct BalooTVApp: App {
    @StateObject private var almacen = Almacen()
    @AppStorage("claveTMDB") private var clave = ""

    init() {
        URLCache.shared = URLCache(memoryCapacity: 40_000_000, diskCapacity: 300_000_000)
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if clave.isEmpty { Bienvenida() } else { Principal() }
            }
            .environmentObject(almacen)
            .preferredColorScheme(.dark)
            .tint(Tema.acento)
            .environment(\.locale, Locale(identifier: "es_ES"))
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
            Pestana { Ajustes() }.tabItem { Label("Ajustes", systemImage: "gearshape.fill") }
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
        }
    }
}

struct Bienvenida: View {
    @AppStorage("claveTMDB") private var clave = ""
    @State private var texto = ""

    var body: some View {
        VStack(spacing: 18) {
            Text("BalooTV").font(.largeTitle.bold())
            Text("Para cargar las fichas en castellano hace falta tu clave gratuita de TMDB.")
                .multilineTextAlignment(.center).foregroundStyle(Tema.texto2)
            Link("Conseguir la clave", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
            TextField("Pega aquí la clave", text: $texto)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Empezar") { clave = texto.trimmingCharacters(in: .whitespacesAndNewlines) }
                .buttonStyle(.borderedProminent)
                .disabled(texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Tema.fondo.ignoresSafeArea())
    }
}
