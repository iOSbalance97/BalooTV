import SwiftUI
import UniformTypeIdentifiers

struct BloqueTMDB: View {
    @AppStorage("claveTMDB") private var clave = ""

    var body: some View {
        Section("TMDB") {
            SecureField("Clave de TMDB", text: $clave)
            Link("Conseguir la clave", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
        }
    }
}

struct BloqueServicios: View {
    @State private var activos = Servicios.activos
    @State private var abierto: Servicio?
    @State private var nueva = ""
    @State private var estados: [Servicio: Servicios.Estado] = [:]
    @State private var comprobando = false

    var body: some View {
        Section {
            ForEach(activos, id: \.servicio) { a in
                HStack {
                    VStack(alignment: .leading) {
                        Text("\((activos.firstIndex { $0.servicio == a.servicio } ?? 0) + 1).º · \(a.servicio.nombre)")
                        Text(estados[a.servicio]?.rawValue ?? "Comprobando…").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Menu {
                        Button("Cambiar la clave") { nueva = ""; abierto = a.servicio }
                        Button("Subir") { mover(a.servicio, -1) }
                        Button("Bajar") { mover(a.servicio, 1) }
                        Button("Quitar", role: .destructive) { guardar(a.servicio, nil) }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            ForEach(Servicio.allCases.filter { s in !activos.contains { $0.servicio == s } }) { s in
                Button("Añadir \(s.nombre)") { nueva = ""; abierto = s }
            }
        } header: {
            Text("Servicios")
                .task { await comprobar() }
                .sheet(item: $abierto) { s in hoja(s) }
        } footer: {
            Text("Se usa el primero que tenga el título listo. Las claves se guardan solo en este iPhone.")
        }
    }

    private func hoja(_ s: Servicio) -> some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Clave de \(s.nombre)", text: $nueva)
                } footer: { Text(s.donde) }
                Button(comprobando ? "Comprobando…" : "Guardar la clave") { Task { await probar(s) } }
                    .disabled(nueva.limpio.isEmpty || comprobando)
                if let e = estados[s], e != .funciona { Text(e.rawValue).foregroundStyle(.red) }
            }
            .navigationTitle(s.nombre)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancelar") { abierto = nil } }
        }
        .presentationDetents([.medium])
    }

    private func probar(_ s: Servicio) async {
        comprobando = true
        defer { comprobando = false }
        let e = await Servicios.estado(s, nueva.limpio)
        estados[s] = e
        if e == .mala { return }
        guardar(s, nueva)
        abierto = nil
    }

    private func guardar(_ s: Servicio, _ c: String?) {
        Servicios.guardar(s, c)
        activos = Servicios.activos
    }

    private func mover(_ s: Servicio, _ paso: Int) {
        var orden = activos.map { $0.servicio }
        guard let i = orden.firstIndex(of: s), orden.indices.contains(i + paso) else { return }
        orden.swapAt(i, i + paso)
        Servicios.ordenar(orden)
        activos = Servicios.activos
    }

    private func comprobar() async {
        for a in activos { estados[a.servicio] = await Servicios.estado(a.servicio, a.clave) }
    }
}

struct BloqueFuentes: View {
    @EnvironmentObject private var almacen: Almacen
    @State private var direccion = ""
    @State private var ocupado = false
    @State private var mensaje: String?

    var body: some View {
        Section {
            ForEach(almacen.addons) { a in
                VStack(alignment: .leading) {
                    Text(a.nombre)
                    // Solo el sitio: el resto de la dirección puede llevar una clave.
                    Text(URL(string: a.plantilla)?.host ?? "").font(.caption).foregroundStyle(.secondary)
                }
            }
            .onDelete { almacen.c.addons.remove(atOffsets: $0) }
            .onMove { almacen.c.addons.move(fromOffsets: $0, toOffset: $1) }
            TextField("Direcciones, una por línea", text: $direccion, axis: .vertical)
                .lineLimit(1...5)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Button(ocupado ? "Comprobando…" : "Añadir") { Task { await anadir() } }
                .disabled(ocupado || direccion.limpio.isEmpty)
            if let mensaje { Text(mensaje).font(.footnote).foregroundStyle(.secondary) }
        } header: {
            Text("Fuentes")
        } footer: {
            Text("Addons de Stremio que tú conectes y tengas derecho a usar. Donde vaya la clave de tu servicio puedes poner {torbox}, {realdebrid}, {premiumize} o {alldebrid}. Desliza para quitar una.")
        }
    }

    private func anadir() async {
        ocupado = true
        defer { ocupado = false }
        var avisos: [String] = [], quedan: [String] = []
        let lineas = direccion.components(separatedBy: .newlines).map { $0.limpio }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
        for l in lineas {
            do {
                let a = try await Addons.instalar(l)
                almacen.poner(a)
                avisos.append(a.daEnlaces || a.daSubtitulos ? "\(a.nombre), añadida." : "\(a.nombre), añadida, pero no da vídeos ni subtítulos.")
            } catch let e {
                avisos.append(e.localizedDescription)
                quedan.append(l)
            }
        }
        direccion = quedan.joined(separator: "\n")
        mensaje = avisos.joined(separator: "\n")
    }
}

struct BloqueTrakt: View {
    @EnvironmentObject private var trakt: Trakt
    @AppStorage("traktId") private var id = ""
    @State private var secreto = Llavero.leer("traktSecreto") ?? ""
    @State private var confirmar = false

    var body: some View {
        Section {
            if let s = trakt.sesion {
                Label(s.usuario.isEmpty ? "Vinculada" : s.usuario, systemImage: "checkmark.circle.fill")
                Button(trakt.sincronizando ? "Sincronizando…" : "Sincronizar ahora") { Task { await trakt.sincronizar() } }
                    .disabled(trakt.sincronizando)
                Button("Desvincular", role: .destructive) { confirmar = true }
                    .confirmationDialog("Solo en este iPhone: tu cuenta de Trakt no cambia.", isPresented: $confirmar, titleVisibility: .visible) {
                        Button("Desvincular", role: .destructive) { trakt.desvincular() }
                    }
            } else if let c = trakt.codigo {
                Text("Escribe este código en Trakt:")
                Text(c.codigo).font(.largeTitle.monospaced().bold()).textSelection(.enabled)
                Button("Copiar el código") { UIPasteboard.general.string = c.codigo }
                Link("Abrir \(c.url.host ?? "trakt.tv")", destination: c.url)
                Button("Cancelar") { trakt.cancelar() }
            } else {
                TextField("Client ID", text: $id).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Client Secret", text: $secreto).onChange(of: secreto) { _, n in Llavero.guardar("traktSecreto", n.limpio) }
                Link("Crear tu app de Trakt", destination: URL(string: "https://trakt.tv/oauth/applications/new")!)
                Button("Vincular Trakt") { trakt.vincular() }.disabled(id.limpio.isEmpty)
            }
            if let a = trakt.aviso { Text(a).font(.footnote).foregroundStyle(.red) }
        } header: {
            Text("Trakt")
        } footer: {
            if trakt.sesion == nil { Text("En «Crear tu app», pon el nombre que quieras y en Redirect uri: urn:ietf:wg:oauth:2.0:oob. Copia aquí el Client ID y el Client Secret.") }
        }
    }
}

struct Ajustes: View {
    @EnvironmentObject private var almacen: Almacen
    @EnvironmentObject private var descargas: Descargas
    @EnvironmentObject private var trakt: Trakt
    @AppStorage("bienvenida") private var bienvenida = false
    @AppStorage("apariencia") private var apariencia = "oscuro"
    @AppStorage("calidadDescarga") private var calidad = "hd"
    @AppStorage("soloWifi") private var soloWifi = true
    @AppStorage("animeCastellano") private var animeCastellano = false
    @AppStorage("modoAvanzado") private var avanzado = false
    @AppStorage("soloDigital") private var soloDigital = false
    @State private var generosP = Catalogo.generosElegidos(.pelicula)
    @State private var generosS = Catalogo.generosElegidos(.serie)
    @State private var copia: URL?
    @State private var importar = false
    @State private var aviso: String?

    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    var body: some View {
        Form {
            BloqueTrakt()
            cuenta
            BloqueServicios()
            BloqueFuentes()
            Section {
                Toggle("Anime en castellano si lo hay", isOn: $animeCastellano)
                Picker("Calidad de descarga", selection: $calidad) {
                    Text("1080p").tag("hd")
                    Text("La mejor").tag("mejor")
                }
                Toggle("Descargar solo con wifi", isOn: $soloWifi)
                if descargas.ocupado > 0 { Text("Las descargas ocupan \(Textos.tamano(descargas.ocupado)).").foregroundStyle(.secondary) }
            } header: { Text("Reproducción") } footer: {
                Text("Sin marcar, el anime va como en BalooTV: en japonés con subtítulos en castellano.")
            }
            Section("Apariencia") {
                Picker("Tema", selection: $apariencia) {
                    Text("Oscuro").tag("oscuro")
                    Text("Claro").tag("claro")
                    Text("Como el sistema").tag("sistema")
                }
            }
            catalogo
            BloqueTMDB()
            Section("Copia de seguridad") {
                if let copia { ShareLink("Guardar o enviar la copia", item: copia) } else { Button("Crear una copia") { copia = almacen.copia() } }
                Button("Restaurar una copia") { importar = true }
                if let aviso { Text(aviso).font(.footnote).foregroundStyle(.secondary) }
                Text("Lleva tus fuentes, tu lista y lo visto. No lleva las claves de los servicios ni la sesión de Trakt, pero sí las que estén escritas en la dirección de una fuente.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Acerca de") {
                Text("BalooTV para iOS \(version)")
                Link("Ver el código", destination: URL(string: "https://github.com/iOSbalance97/BalooTV")!)
                Button("Repetir los primeros pasos") { bienvenida = false }
                Text("Basada en BalooTV y NuvioTV. Licencia GPL-3.0. Usa la API de TMDB y Trakt, que no la respaldan ni la certifican.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Tema.fondo.ignoresSafeArea())
        .navigationTitle("Ajustes")
        .fileImporter(isPresented: $importar, allowedContentTypes: [.json]) { r in
            if case .success(let u) = r { aviso = almacen.restaurar(u) ? "Copia restaurada." : "Ese fichero no es una copia de BalooTV." }
        }
    }

    @ViewBuilder private var cuenta: some View {
        let aparcadas = almacen.c.cola.filter { $0.fallos >= 3 }
        if !aparcadas.isEmpty {
            Section("Sin subir a Trakt") {
                Text("Trakt no ha admitido \(aparcadas.count) cambios.")
                Button("Reintentar") { trakt.reintentar() }
                Button("Descartar", role: .destructive) { almacen.c.cola.removeAll { $0.fallos >= 3 } }
            }
        }
        if !almacen.c.ocultas.isEmpty {
            Section("Series ocultas") {
                ForEach(almacen.c.ocultas) { t in
                    HStack {
                        Text(t.nombre)
                        Spacer()
                        Button("Devolver") { almacen.devolver(t) }
                    }
                }
            }
        }
    }

    @ViewBuilder private var catalogo: some View {
        Section("Catálogo") {
            Toggle("Modo avanzado", isOn: $avanzado)
            if avanzado {
                Toggle("Solo películas ya en digital", isOn: $soloDigital)
                DisclosureGroup("Géneros de películas") {
                    ForEach(Catalogo.generos.filter { $0.pelicula != nil }) { g in fila(g, .pelicula, generosP) }
                }
                DisclosureGroup("Géneros de series") {
                    ForEach(Catalogo.generos.filter { $0.serie != nil }) { g in fila(g, .serie, generosS) }
                }
            }
        }
    }

    private func fila(_ g: Catalogo.Genero, _ tipo: Tipo, _ elegidos: Set<String>) -> some View {
        Button {
            Catalogo.alternarGenero(g.id, tipo)
            if tipo == .pelicula { generosP = Catalogo.generosElegidos(tipo) } else { generosS = Catalogo.generosElegidos(tipo) }
        } label: {
            HStack {
                Text(g.nombre).foregroundStyle(Color.primary)
                Spacer()
                if elegidos.contains(g.id) { Image(systemName: "checkmark") }
            }
        }
    }
}
