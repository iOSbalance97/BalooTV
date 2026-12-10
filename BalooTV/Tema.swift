import SwiftUI

enum Tema {
    static let fondo = Color(red: 0x0E / 255, green: 0x0E / 255, blue: 0x10 / 255)
    static let superficie = Color(red: 0x1B / 255, green: 0x1B / 255, blue: 0x1F / 255)
    static let acento = Color(red: 0xC8 / 255, green: 0x76 / 255, blue: 0x2E / 255)
    static let nota = Color(red: 0xF5 / 255, green: 0xC5 / 255, blue: 0x18 / 255)
    static let texto2 = Color.white.opacity(0.70)
}

struct Cartel: View {
    let titulo: Titulo
    var ancho: CGFloat? = 112

    var body: some View {
        Imagen(url: TMDB.imagen(titulo.poster))
            .aspectRatio(2 / 3, contentMode: .fit)
            .frame(width: ancho)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityLabel(titulo.nombre)
    }
}

struct Imagen: View {
    let url: URL?

    var body: some View {
        Color.white.opacity(0.06)
            .overlay {
                AsyncImage(url: url) { fase in
                    if let img = fase.image { img.resizable().scaledToFill() }
                }
            }
            .clipped()
    }
}

struct FilaCarteles: View {
    let nombre: String
    let titulos: [Titulo]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(nombre).font(.title3.bold()).padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(titulos) { t in
                        NavigationLink(value: t) { Cartel(titulo: t) }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(height: 168)
        }
    }
}

struct Rejilla: View {
    let titulos: [Titulo]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
            ForEach(titulos) { t in
                NavigationLink(value: t) { Cartel(titulo: t, ancho: nil) }.buttonStyle(.plain)
            }
        }
        .padding(16)
    }
}

/// Una fila que se carga sola al aparecer.
struct FilaCatalogo: View {
    let fila: Fila
    var plataforma: Int?
    @State private var titulos: [Titulo]?
    @State private var error: String?

    var body: some View {
        Group {
            if let error {
                VStack(alignment: .leading, spacing: 6) {
                    Text(fila.nombre).font(.title3.bold())
                    Button("\(error) Toca para reintentar.") { Task { await cargar() } }
                        .font(.footnote).tint(Tema.acento)
                }
                .padding(.horizontal, 16)
            } else if let titulos {
                if !titulos.isEmpty { FilaCarteles(nombre: fila.nombre, titulos: titulos) }
            } else {
                FilaCarteles(nombre: fila.nombre, titulos: []).redacted(reason: .placeholder)
            }
        }
        .task(id: "\(fila.id)-\(plataforma ?? 0)") { await cargar() }
    }

    private func cargar() async {
        error = nil
        do {
            let a = try await Catalogo.cargar(fila, plataforma: plataforma)
            titulos = a
            // La segunda página alarga la fila; si falla, vale con la primera.
            if let b = try? await Catalogo.cargar(fila, plataforma: plataforma, pagina: 2) {
                let ya = Set(a.map { $0.id })
                titulos = a + b.filter { !ya.contains($0.id) }
            }
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch let e {
            error = e.localizedDescription
        }
    }
}
