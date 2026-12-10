import SwiftUI
import AVFoundation
import MediaPlayer
import VLCKitSPM

struct Pista: Identifiable, Hashable {
    let id: Int32
    let nombre: String
}

enum ClasificadorPistas {
    private static let espana = Rx(#"castellano|espana|\bspain\b|european|es-es"#)
    private static let latino = Rx(#"latin|\blat\b|latam|419|mexic"#)
    private static let espanol = Rx(#"espanol|spanish|\bspa\b|\besp\b"#)
    private static let japones = Rx(#"japon|japanes|\bjpn?\b"#)
    private static let forzados = Rx("forzad|forced")
    private static let publicidad = Rx(#"comentario|commentary"#)

    private static func puntos(_ nombre: String) -> Int {
        let t = nombre.normalizado
        if publicidad.casa(t) { return 0 }
        if espana.casa(t) { return 3 }
        if latino.casa(t) { return 0 }
        return espanol.casa(t) ? 2 : 0
    }
    static func castellana(_ l: [Pista]) -> Pista? {
        let m = l.map { puntos($0.nombre) }.max() ?? 0
        return m > 0 ? l.first { puntos($0.nombre) == m } : nil
    }
    static func japonesa(_ l: [Pista]) -> Pista? { l.first { japones.casa($0.nombre.normalizado) } }
    static func esForzada(_ p: Pista) -> Bool { forzados.casa(p.nombre.normalizado) }
    static func esEspanola(_ p: Pista) -> Bool { puntos(p.nombre) > 0 }
}

/// El motor: VLC, que abre MKV y los audios AC3, E-AC3 y DTS.
@MainActor
final class Motor: ObservableObject {
    let lienzo = UIView()
    private let vlc = VLCMediaPlayer()
    private var reloj: Timer?
    private var elegidas = false
    private var jugando = 0
    private var retomar: Double?
    private var anime = false
    private var externosPendientes: [SubtituloExterno] = []
    private var sinSubtitulo = false

    @Published var segundos: Double = 0
    @Published var duracion: Double = 0
    @Published var sonando = false
    @Published var cargando = true
    @Published var fallo = false
    @Published var terminado = false
    @Published var audios: [Pista] = []
    @Published var subtitulos: [Pista] = []
    @Published var audio: Int32 = -1
    @Published var subtitulo: Int32 = -1
    @Published var desfase: Double = 0
    @Published var llenar = false
    @Published var velocidad: Float = 1

    var alAvanzar: (() -> Void)?

    /// `desde`: segundos donde empezar, o, si viene de Trakt, la parte vista (0–1) en `parte`.
    func abrir(_ url: URL, agente: String?, referer: String?, desde: Double, parte: Double?, anime: Bool) {
        parar()
        self.anime = anime
        segundos = 0; duracion = 0; jugando = 0; elegidas = false; sinSubtitulo = false
        cargando = true; fallo = false; terminado = false; desfase = 0; llenar = false; velocidad = 1
        audios = []; subtitulos = []
        retomar = parte
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        lienzo.backgroundColor = .black
        let media: VLCMedia? = VLCMedia(url: url)
        media?.addOption(":network-caching=3000")
        if let agente { media?.addOption(":http-user-agent=\(agente)") }
        if let referer { media?.addOption(":http-referrer=\(referer)") }
        if desde > 0 { media?.addOption(":start-time=\(Int(desde))") }
        vlc.drawable = lienzo
        vlc.media = media
        vlc.scaleFactor = 0
        vlc.play()
        reloj = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.mirar() }
        }
    }

    private func parar() {
        reloj?.invalidate()
        reloj = nil
        vlc.stop()
    }

    func cerrar() {
        parar()
        vlc.drawable = nil
        UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func mirar() {
        guard reloj != nil else { return }
        switch vlc.state {
        case .error:
            fallo = true
            cargando = false
        case .ended:
            // Si se acaba sin haber llegado casi al final, es que el enlace se ha cortado.
            if segundos < 5 || (duracion > 0 && segundos / duracion < 0.8) { fallo = true } else if !terminado { terminado = true }
            cargando = false
        default:
            break
        }
        sonando = vlc.isPlaying
        let ahora = Double(vlc.time.intValue) / 1000
        if ahora > 0 {
            if ahora != segundos { cargando = false }
            segundos = ahora
        }
        duracion = max(0, Double(vlc.media?.length.intValue ?? 0) / 1000)
        let a = pistas(vlc.audioTrackNames, vlc.audioTrackIndexes).filter { $0.id != -1 }
        if a != audios { audios = a }
        let s = pistas(vlc.videoSubTitlesNames, vlc.videoSubTitlesIndexes)
        if s != subtitulos { subtitulos = s }
        audio = vlc.currentAudioTrackIndex
        subtitulo = vlc.currentVideoSubTitleIndex
        guard sonando && segundos > 0 else { return }
        if let r = retomar, duracion > 0 {
            retomar = nil
            if r * duracion > 60 { ir(a: r * duracion) }
        }
        jugando += 1
        if jugando == 3 && !elegidas { elegirPistas() }
        if jugando % 20 == 0 { alAvanzar?() }
    }

    private func pistas(_ nombres: [Any], _ indices: [Any]) -> [Pista] {
        zip(nombres, indices).compactMap { n, i in
            guard let nombre = n as? String, let indice = i as? NSNumber else { return nil }
            return Pista(id: indice.int32Value, nombre: indice.int32Value == -1 ? "Ninguno" : nombre)
        }
    }

    /// Audio en castellano si lo hay (con él, solo los forzados); si no, subtítulos en castellano. En anime, japonés.
    private func elegirPistas() {
        elegidas = true
        var enCastellano = false
        if anime {
            if let j = ClasificadorPistas.japonesa(audios), j.id != audio { ponerAudio(j.id) }
        } else if let p = ClasificadorPistas.castellana(audios) {
            enCastellano = true
            if p.id != audio { ponerAudio(p.id) }
        }
        let textos = subtitulos.filter { $0.id != -1 && ClasificadorPistas.esEspanola($0) }
        if enCastellano {
            ponerSubtitulo(textos.first { ClasificadorPistas.esForzada($0) }?.id ?? -1)
        } else if let p = ClasificadorPistas.castellana(textos.filter { !ClasificadorPistas.esForzada($0) }) {
            ponerSubtitulo(p.id)
        } else if audios.count <= 1 && !anime && !audios.contains(where: { $0.nombre.contains("[") }) {
            // Una sola pista sin idioma: no se sabe, así que no se molesta con subtítulos.
        } else {
            sinSubtitulo = true
            ponerExterno()
        }
    }

    /// Los subtítulos de fuera llegan después: si hacen falta, el primero se pone solo.
    func hay(_ externos: [SubtituloExterno]) {
        externosPendientes = externos
        ponerExterno()
    }

    private func ponerExterno() {
        guard elegidas, sinSubtitulo, let s = externosPendientes.first else { return }
        sinSubtitulo = false
        Task { await anadir(s) }
    }

    func alternar() { if vlc.isPlaying { vlc.pause() } else { vlc.play() } }
    func pausar() { if vlc.isPlaying { vlc.pause() } }

    func ir(a s: Double) {
        let destino = duracion > 0 ? min(max(0, s), max(0, duracion - 2)) : max(0, s)
        segundos = destino
        cargando = true
        vlc.time = VLCTime(int: Int32(destino * 1000))
    }

    func saltar(_ s: Double) { ir(a: segundos + s) }

    func ponerAudio(_ id: Int32) {
        vlc.currentAudioTrackIndex = id
        audio = id
    }

    func ponerSubtitulo(_ id: Int32) {
        vlc.currentVideoSubTitleIndex = id
        subtitulo = id
    }

    func ponerDesfase(_ s: Double) {
        desfase = min(60, max(-60, s))
        vlc.currentVideoSubTitleDelay = Int(desfase * 1_000_000)
    }

    func ponerVelocidad(_ v: Float) {
        velocidad = v
        vlc.rate = v
    }

    /// VLC necesita los subtítulos en un fichero con su extensión.
    func anadir(_ s: SubtituloExterno) async {
        guard let (datos, _) = try? await URLSession.shared.data(from: s.url) else { return }
        let e = s.url.pathExtension.lowercased()
        let ext = ["srt", "vtt", "ass", "ssa", "sub"].contains(e) ? e : "srt"
        let destino = FileManager.default.temporaryDirectory.appending(path: "\(s.id.uuidString).\(ext)")
        guard (try? datos.write(to: destino)) != nil else { return }
        anadir(destino)
    }

    func anadir(_ fichero: URL) { _ = vlc.addPlaybackSlave(fichero, type: .subtitle, enforce: true) }

    /// Llena la pantalla recortando los bordes, o enseña el vídeo entero.
    func alternarLlenar() {
        llenar.toggle()
        let v = vlc.videoSize, caja = lienzo.bounds.size, escala = UIScreen.main.scale
        guard llenar, v.width > 0, v.height > 0 else { vlc.scaleFactor = 0; return }
        vlc.scaleFactor = Float(max(caja.width * escala / v.width, caja.height * escala / v.height))
    }
}

/// De «quiero ver esto» al vídeo: busca, elige, salta de fuente si una falla y apunta por dónde vas.
@MainActor
final class Funcion: ObservableObject {
    enum Estado { case buscando, abriendo, viendo, fallo(String) }

    @Published var estado = Estado.buscando
    @Published var pedido: Pedido
    @Published var lista: [Fuente] = []
    @Published var actual: Fuente?
    @Published var saltos = Saltos()
    @Published var externos: [SubtituloExterno] = []
    @Published var vose: Fuente?
    @Published var descartado = false

    let motor = Motor()
    let episodios: [Pedido]
    private var almacen: Almacen?
    private var descargas: Descargas?
    private var elegida: Fuente?
    private var enlaces: [Enlace] = []
    private var peticion = Peticion()
    private var fallidas = Set<URL>()
    private var caidos = Set<Servicio>()
    private var intentos = 0
    private var trabajo: Task<Void, Never>?
    private var grupo: String?
    private var empezado = false
    private var apuntado = false

    init(_ p: Pedido, _ episodios: [Pedido], _ elegida: Fuente?) {
        pedido = p
        self.episodios = episodios
        self.elegida = elegida
    }

    var siguiente: Pedido? {
        guard let i = episodios.firstIndex(of: pedido), i + 1 < episodios.count else { return nil }
        return episodios[i + 1]
    }

    func arrancar(_ a: Almacen, _ d: Descargas) {
        guard almacen == nil else { return }
        almacen = a
        descargas = d
        motor.alAvanzar = { [weak self] in self?.guardar() }
        mandosDelSistema()
        empezar()
    }

    private func empezar() {
        trabajo?.cancel()
        estado = .buscando
        lista = []
        actual = nil
        vose = nil
        saltos = Saltos()
        externos = []
        fallidas = []
        caidos = []
        intentos = 0
        descartado = false
        empezado = false
        apuntado = false
        let p = pedido
        Task {
            let s = await Saltos.buscar(p)
            if pedido == p { saltos = s }
        }
        if let d = descargas?.de(p.clave), d.estado == .completa, let u = d.url {
            abrir(u, nil)
            if let s = d.subtitulo {
                let f = Descargas.carpeta.appending(path: s)
                externos = [SubtituloExterno(idioma: "spa", url: f)]
                motor.hay(externos)
            }
            return
        }
        trabajo = Task { await buscar() }
        Task {
            guard let almacen else { return }
            let s = await Addons.subtitulos(p, almacen.addons)
            if pedido == p {
                externos = s
                motor.hay(s)
            }
        }
    }

    private func buscar() async {
        guard let almacen else { return }
        if let f = elegida {
            elegida = nil
            actual = f
            lista = [f]
            Task {
                let p = pedido
                let (e, h, q) = await Addons.elegir(p, almacen.addons, Preferencias())
                if pedido == p {
                    lista = e.lista
                    enlaces = h.enlaces
                    peticion = q
                }
            }
            await resolver(f)
            return
        }
        if pedido.imdb == nil {
            pedido.imdb = (try? await TMDB.ficha(pedido.titulo.tipo, pedido.titulo.tmdb))?.imdb
        }
        async let hallado = Addons.buscar(pedido, almacen.addons)
        async let q = Datos.peticion(pedido)
        let h = await hallado
        peticion = await q
        if Task.isCancelled { return }
        enlaces = h.enlaces
        let e = elegir()
        lista = e.lista
        vose = e.mejor == nil ? e.vose.first : nil
        if let m = e.mejor {
            await resolver(m)
        } else if h.enlaces.isEmpty && h.sinDireccion > 0 {
            estado = .fallo("Tus fuentes solo dan torrents para esto, y la app necesita enlaces directos.")
        } else if h.enlaces.isEmpty && !h.fallos.isEmpty {
            estado = .fallo("Las fuentes no responden (" + h.fallos.joined(separator: ", ") + ").")
        } else {
            estado = .fallo(e.motivo)
        }
    }

    private func elegir() -> Eleccion {
        let quedan = enlaces.filter { e in !fallidas.contains(e.url) && !(e.servicio.map { caidos.contains($0) } ?? false) }
        return Selector.elegir(quedan, peticion, Preferencias(), orden: Servicios.activos.map { $0.servicio }, grupo: grupo)
    }

    private func resolver(_ f: Fuente) async {
        actual = f
        estado = .abriendo
        switch await Resolutor.resolver(f.enlace) {
        case .lista(let u, _):
            if Task.isCancelled { return }
            grupo = f.enlace.grupo
            abrir(u, f)
        case .fallo(let causa, let cuenta):
            if Task.isCancelled { return }
            await saltar(f, causa, cuenta)
        }
    }

    /// Si una fuente falla, otra que el selector elegiría solo: como mucho cuatro.
    private func saltar(_ f: Fuente, _ causa: String, _ cuenta: Bool) async {
        fallidas.insert(f.enlace.url)
        if cuenta, let s = f.enlace.servicio { caidos.insert(s) }
        intentos += 1
        let e = elegir()
        if intentos <= 4, let otra = e.mejor { await resolver(otra) } else { estado = .fallo(causa) }
    }

    /// El vídeo no se abre o se corta.
    func falla() {
        guard let f = actual else {
            estado = .fallo("No se puede reproducir este archivo.")
            return
        }
        guardar()
        trabajo?.cancel()
        trabajo = Task { await saltar(f, "No se puede reproducir esta fuente.", false) }
    }

    func cambiar(_ f: Fuente) {
        guardar()
        motor.pausar()
        trabajo?.cancel()
        intentos = 0
        trabajo = Task { await resolver(f) }
    }

    func reintentar() { empezar() }

    private func abrir(_ u: URL, _ f: Fuente?) {
        estado = .viendo
        let a = almacen?.avance(pedido.clave).flatMap { $0.terminado ? nil : $0 }
        let deTrakt = a?.deTrakt == true
        motor.abrir(u, agente: f?.enlace.agente, referer: f?.enlace.referer,
                    desde: deTrakt ? 0 : max(0, (a?.segundos ?? 0) - 3), parte: deTrakt ? a?.parte : nil,
                    anime: pedido.titulo.esAnime && !UserDefaults.standard.bool(forKey: "animeCastellano"))
        if !externos.isEmpty { motor.hay(externos) }
    }

    // MARK: apuntar

    private var parte: Double { motor.duracion > 0 ? motor.segundos / motor.duracion : 0 }

    func guardar() {
        ponerEnSistema()
        // Al pasar del 80 % se da por visto una vez; después no se vuelve a apuntar.
        guard let almacen, !apuntado else { return }
        if parte >= 0.8 { apuntado = true }
        almacen.apuntar(pedido, segundos: motor.segundos, duracion: motor.duracion, siguiente: siguiente)
    }

    func cambiaSonando(_ suena: Bool) {
        guard case .viendo = estado, motor.duracion > 0 else { return }
        if suena {
            empezado = true
            Trakt.comun.scrobble("start", pedido, parte)
        } else if empezado && !motor.terminado {
            guardar()
            Trakt.comun.scrobble("pause", pedido, parte)
        }
        ponerEnSistema()
    }

    private func parar(_ p: Double) {
        guardar()
        if empezado { Trakt.comun.scrobble("stop", pedido, p) }
        empezado = false
    }

    func pasar() {
        guard let s = siguiente else { return }
        parar(max(parte, motor.terminado ? 1 : parte))
        motor.pausar()
        pedido = s
        empezar()
    }

    func cerrar() {
        trabajo?.cancel()
        parar(motor.terminado ? 1 : parte)
        motor.cerrar()
        let c = MPRemoteCommandCenter.shared()
        for x in [c.playCommand, c.pauseCommand, c.togglePlayPauseCommand, c.skipForwardCommand, c.skipBackwardCommand] as [MPRemoteCommand] { x.removeTarget(nil) }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: los mandos de iOS

    private func mandosDelSistema() {
        let c = MPRemoteCommandCenter.shared()
        func orden(_ x: MPRemoteCommand, _ f: @escaping @MainActor (Motor) -> Void) {
            x.addTarget { [weak motor] _ in
                Task { @MainActor in if let motor { f(motor) } }
                return .success
            }
        }
        c.skipForwardCommand.preferredIntervals = [10]
        c.skipBackwardCommand.preferredIntervals = [10]
        orden(c.playCommand) { if !$0.sonando { $0.alternar() } }
        orden(c.pauseCommand) { $0.pausar() }
        orden(c.togglePlayPauseCommand) { $0.alternar() }
        orden(c.skipForwardCommand) { $0.saltar(10) }
        orden(c.skipBackwardCommand) { $0.saltar(-10) }
    }

    private func ponerEnSistema() {
        var info: [String: Any] = [:]
        info[MPMediaItemPropertyTitle] = pedido.titulo.nombre
        info[MPMediaItemPropertyArtist] = pedido.etiqueta ?? ""
        info[MPMediaItemPropertyPlaybackDuration] = motor.duracion
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = motor.segundos
        info[MPNowPlayingInfoPropertyPlaybackRate] = motor.sonando ? Double(motor.velocidad) : 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}

struct Lienzo: UIViewRepresentable {
    let vista: UIView
    func makeUIView(context: Context) -> UIView { vista }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// El volumen del sistema, sin su cartel.
enum Volumen {
    @MainActor static let vista = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
    @MainActor static var nivel: Float {
        get { AVAudioSession.sharedInstance().outputVolume }
        set { (vista.subviews.first { $0 is UISlider } as? UISlider)?.value = newValue }
    }
}

struct ReproductorView: View {
    @StateObject private var funcion: Funcion

    init(pedido: Pedido, episodios: [Pedido] = [], elegida: Fuente? = nil) {
        _funcion = StateObject(wrappedValue: Funcion(pedido, episodios, elegida))
    }

    var body: some View { PantallaReproductor(funcion: funcion, motor: funcion.motor) }
}

struct PantallaReproductor: View {
    @ObservedObject var funcion: Funcion
    @ObservedObject var motor: Motor
    @EnvironmentObject private var almacen: Almacen
    @EnvironmentObject private var descargas: Descargas
    @Environment(\.dismiss) private var cerrar
    @State private var mandos = true
    @State private var bloqueado = false
    @State private var arrastre: Double?
    @State private var hoja: Hoja?
    @State private var toque = 0
    @State private var ajuste: (icono: String, nivel: Double)?
    @State private var inicio: Double?

    enum Hoja: Int, Identifiable {
        case audio, subtitulos, fuentes
        var id: Int { rawValue }
    }

    private var viendo: Bool {
        if case .viendo = funcion.estado { return true }
        return false
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Lienzo(vista: motor.lienzo).ignoresSafeArea().opacity(viendo ? 1 : 0)
            Lienzo(vista: Volumen.vista).frame(width: 1, height: 1).opacity(0.01).allowsHitTesting(false)
            if viendo {
                gestos
                if motor.cargando && !motor.fallo { ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false) }
                if mandos && !bloqueado { controles.transition(.opacity) }
                if mandos && bloqueado { candado }
                if !bloqueado { oferta }
                if let a = ajuste { medidor(a.icono, a.nivel) }
            } else {
                espera
            }
        }
        .foregroundStyle(Color.white)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .environment(\.colorScheme, .dark)
        .onAppear {
            girar(.landscape)
            funcion.arrancar(almacen, descargas)
        }
        .onDisappear {
            funcion.cerrar()
            girar(.portrait)
        }
        .onChange(of: motor.sonando) { _, si in
            toque += 1
            funcion.cambiaSonando(si)
        }
        .onChange(of: motor.fallo) { _, si in if si { funcion.falla() } }
        .onChange(of: motor.terminado) { _, fin in
            guard fin else { return }
            if funcion.siguiente != nil && !funcion.descartado { funcion.pasar() } else { cerrar() }
        }
        .task(id: toque) {
            // Los mandos se esconden solos a los cuatro segundos.
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled && arrastre == nil && motor.sonando { withAnimation { mandos = false } }
        }
        .sheet(item: $hoja) { h in
            switch h {
            case .audio: HojaAudio(motor: motor)
            case .subtitulos: HojaSubtitulos(motor: motor, externos: funcion.externos)
            case .fuentes: hojaFuentes
            }
        }
    }

    // MARK: gestos

    /// Un toque enseña los mandos; dos, a los lados, saltan 10 segundos. Arrastrar: brillo a la izquierda, volumen a la derecha.
    private var gestos: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                zona(-10, g.size.height)
                zona(10, g.size.height)
            }
        }
        .ignoresSafeArea()
    }

    private func zona(_ s: Double, _ alto: CGFloat) -> some View {
        Color.clear.contentShape(Rectangle())
            .onTapGesture(count: 2) { if !bloqueado { motor.saltar(s) } }
            .onTapGesture { withAnimation { mandos.toggle() }; toque += 1 }
            .gesture(DragGesture(minimumDistance: 20)
                .onChanged { d in arrastrar(d, brillo: s < 0, alto: alto) }
                .onEnded { _ in inicio = nil; ajuste = nil })
    }

    private func arrastrar(_ d: DragGesture.Value, brillo: Bool, alto: CGFloat) {
        // Ni los bordes ni los arrastres de lado.
        guard !bloqueado, alto > 0, d.startLocation.y > 40, d.startLocation.y < alto - 40 else { return }
        if inicio == nil {
            guard abs(d.translation.height) > abs(d.translation.width) else { return }
            inicio = brillo ? Double(UIScreen.main.brightness) : Double(Volumen.nivel)
        }
        guard let inicio else { return }
        let n = min(1, max(0, inicio - Double(d.translation.height / (alto * 0.8))))
        if brillo { UIScreen.main.brightness = CGFloat(n) } else { Volumen.nivel = Float(n) }
        ajuste = (icono: brillo ? "sun.max.fill" : "speaker.wave.2.fill", nivel: n)
    }

    private func medidor(_ icono: String, _ nivel: Double) -> some View {
        VStack {
            HStack(spacing: 10) {
                Image(systemName: icono)
                ProgressView(value: nivel).tint(.white).frame(width: 140)
            }
            .padding(14)
            .background(Color.black.opacity(0.7), in: Capsule())
            .padding(.top, 20)
            Spacer()
        }
        .allowsHitTesting(false)
    }

    private var candado: some View {
        VStack {
            Spacer()
            boton("lock.fill", "Desbloquear la pantalla", 26) { bloqueado = false }
                .padding(14).background(Color.black.opacity(0.6), in: Circle())
        }
        .padding(30)
    }

    // MARK: controles

    private var controles: some View {
        VStack {
            arriba
            Spacer()
            centro
            Spacer()
            abajo
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.45).ignoresSafeArea().allowsHitTesting(false))
    }

    private var arriba: some View {
        HStack(spacing: 10) {
            boton("xmark", "Cerrar") { cerrar() }
            VStack(alignment: .leading, spacing: 1) {
                Text(funcion.pedido.rotulo).font(.headline).lineLimit(1)
                Text([funcion.pedido.nombreEpisodio, funcion.actual?.linea].compactMap { $0 }.joined(separator: " · ")).font(.caption).lineLimit(1).opacity(0.8)
            }
            Spacer()
            Menu {
                ForEach([Float(0.75), 1, 1.25, 1.5, 2], id: \.self) { v in
                    Button { motor.ponerVelocidad(v) } label: {
                        if motor.velocidad == v { Label(rotulo(v), systemImage: "checkmark") } else { Text(rotulo(v)) }
                    }
                }
            } label: { Image(systemName: "speedometer").font(.system(size: 20, weight: .semibold)).frame(minWidth: 44, minHeight: 44) }
                .accessibilityLabel("Velocidad")
            boton("arrow.up.left.and.arrow.down.right", "Llenar la pantalla") { motor.alternarLlenar() }
            if funcion.lista.count > 1 { boton("rectangle.stack", "Cambiar fuente") { hoja = .fuentes } }
            boton("waveform", "Audio") { hoja = .audio }
            boton("captions.bubble", "Subtítulos") { hoja = .subtitulos }
        }
    }

    private func rotulo(_ v: Float) -> String { "\(v.formatted())×" }

    private var centro: some View {
        HStack(spacing: 56) {
            boton("gobackward.10", "Atrasar 10 segundos", 34) { motor.saltar(-10) }
            boton(motor.sonando ? "pause.fill" : "play.fill", motor.sonando ? "Pausa" : "Reproducir", 48) { motor.alternar() }
            boton("goforward.10", "Adelantar 10 segundos", 34) { motor.saltar(10) }
        }
    }

    private var abajo: some View {
        VStack(spacing: 0) {
            Slider(value: posicion, in: 0...max(1, motor.duracion), onEditingChanged: { empieza in
                if empieza {
                    arrastre = motor.segundos
                } else {
                    if let a = arrastre { motor.ir(a: a) }
                    arrastre = nil
                    toque += 1
                }
            })
            .tint(Tema.acento)
            HStack {
                Text("\(Textos.tiempo(arrastre ?? motor.segundos)) / \(Textos.tiempo(motor.duracion))")
                Spacer()
                if motor.duracion > 0 {
                    Text("Termina a las " + Fechas.hora(Date().addingTimeInterval((motor.duracion - motor.segundos) / Double(motor.velocidad))))
                }
                if funcion.siguiente != nil { boton("forward.end.fill", "Siguiente episodio") { funcion.pasar() } }
                boton("lock.open", "Bloquear la pantalla") { bloqueado = true }
            }
            .font(.footnote.monospacedDigit())
        }
    }

    private var posicion: Binding<Double> {
        Binding(get: { min(arrastre ?? motor.segundos, max(1, motor.duracion)) }, set: { arrastre = $0 })
    }

    // MARK: saltar intro y siguiente

    @ViewBuilder private var oferta: some View {
        let s = motor.segundos
        if let r = funcion.saltos.intro, r.contains(s) {
            flotante { principal("Saltar intro") { motor.ir(a: r.upperBound) } }
        } else if let r = funcion.saltos.resumen, r.contains(s) {
            flotante { principal("Saltar resumen") { motor.ir(a: r.upperBound) } }
        } else if funcion.siguiente != nil && !funcion.descartado && motor.duracion > 60 {
            let creditos = funcion.saltos.creditos ?? (motor.duracion - 30)
            if s >= creditos && s > motor.duracion * 0.5 {
                let faltan = max(0, 10 - Int(s - creditos))
                flotante {
                    HStack(spacing: 12) {
                        Text("Siguiente episodio en \(faltan) s").font(.subheadline.weight(.semibold))
                        principal("Ver ahora") { funcion.pasar() }
                        Button("Cancelar") { funcion.descartado = true }
                    }
                    .padding(12)
                    .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 16))
                }
                .onChange(of: faltan) { _, n in if n == 0 && motor.sonando { funcion.pasar() } }
            }
        }
    }

    private func flotante<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                c()
            }
        }
        .padding(.trailing, 24)
        .padding(.bottom, 92)
    }

    private func principal(_ texto: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            Text(texto).font(.subheadline.bold()).padding(.horizontal, 18).padding(.vertical, 11)
                .background(Color.white, in: Capsule()).foregroundStyle(Color.black)
        }
        .buttonStyle(.plain)
    }

    // MARK: mientras no se ve nada

    private var espera: some View {
        VStack(spacing: 16) {
            HStack {
                boton("xmark", "Volver") { cerrar() }
                Spacer()
            }
            Spacer()
            Text(funcion.pedido.rotulo).font(.title2.bold()).multilineTextAlignment(.center)
            switch funcion.estado {
            case .buscando:
                ProgressView().tint(.white)
                Text(funcion.pedido.titulo.esAnime ? "Buscando la mejor fuente…" : "Buscando la mejor fuente en castellano…").opacity(0.8)
            case .abriendo:
                ProgressView().tint(.white)
                Text(funcion.actual?.linea ?? "Preparando el vídeo…").opacity(0.8)
            case .fallo(let causa):
                Text(causa).multilineTextAlignment(.center).opacity(0.8)
                HStack(spacing: 12) {
                    if let v = funcion.vose { principal("Ver en versión original") { funcion.cambiar(v) } }
                    if !funcion.lista.isEmpty { principal("Cambiar fuente") { hoja = .fuentes } }
                    Button("Reintentar") { funcion.reintentar() }
                }
            case .viendo:
                EmptyView()
            }
            Spacer()
        }
        .padding(20)
    }

    private var hojaFuentes: some View {
        NavigationStack {
            List(funcion.lista) { f in
                Button { hoja = nil; funcion.cambiar(f) } label: { FilaFuente(f: f, suena: f.enlace.url == funcion.actual?.enlace.url) }
            }
            .navigationTitle("Cambiar fuente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { hoja = nil } }
        }
    }

    private func boton(_ icono: String, _ nombre: String, _ talla: CGFloat = 20, _ accion: @escaping () -> Void) -> some View {
        Button { accion(); toque += 1 } label: {
            Image(systemName: icono).font(.system(size: talla, weight: .semibold))
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(nombre)
    }

    private func girar(_ hacia: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom == .phone,
              let escena = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        escena.requestGeometryUpdate(.iOS(interfaceOrientations: hacia)) { _ in }
    }
}

struct FilaOpcion: View {
    let nombre: String
    let elegida: Bool
    let accion: () -> Void

    var body: some View {
        Button(action: accion) {
            HStack {
                Text(nombre).foregroundStyle(Color.primary)
                Spacer()
                if elegida { Image(systemName: "checkmark").foregroundStyle(Tema.acento) }
            }
        }
    }
}

struct HojaAudio: View {
    @ObservedObject var motor: Motor
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        NavigationStack {
            List(motor.audios) { p in
                FilaOpcion(nombre: p.nombre, elegida: motor.audio == p.id) { motor.ponerAudio(p.id); cerrar() }
            }
            .navigationTitle("Audio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { cerrar() } }
        }
    }
}

struct HojaSubtitulos: View {
    @ObservedObject var motor: Motor
    let externos: [SubtituloExterno]
    @Environment(\.dismiss) private var cerrar

    /// En español primero; el resto, a mano por si acaso.
    private var pistas: [Pista] {
        let e = motor.subtitulos.filter { $0.id == -1 || ClasificadorPistas.esEspanola($0) }
        return e + motor.subtitulos.filter { x in !e.contains(x) }
    }

    private var texto: String {
        if motor.desfase == 0 { return "Sin ajustar" }
        let n = String(format: "%.2f s", locale: Locale(identifier: "es_ES"), abs(motor.desfase))
        return (motor.desfase < 0 ? "Adelantados " : "Retrasados ") + n
    }

    var body: some View {
        NavigationStack {
            List {
                Section("En el vídeo") {
                    if pistas.isEmpty { Text("Esta fuente no trae subtítulos").foregroundStyle(.secondary) }
                    ForEach(pistas) { p in
                        FilaOpcion(nombre: p.nombre, elegida: motor.subtitulo == p.id) { motor.ponerSubtitulo(p.id) }
                    }
                }
                if !externos.isEmpty {
                    Section("Descargados, en español") {
                        ForEach(Array(externos.enumerated()), id: \.element.id) { i, s in
                            FilaOpcion(nombre: "Español \(i + 1)", elegida: false) { Task { await motor.anadir(s) } }
                        }
                    }
                }
                Section {
                    Text(texto)
                    Button("Adelantar 0,25 s") { motor.ponerDesfase(motor.desfase - 0.25) }
                    Button("Retrasar 0,25 s") { motor.ponerDesfase(motor.desfase + 0.25) }
                    Button("Restablecer") { motor.ponerDesfase(0) }.disabled(motor.desfase == 0)
                } header: { Text("Sincronizar") } footer: {
                    Text("Si salen tarde, adelántalos; si salen antes de tiempo, retrásalos.")
                }
            }
            .navigationTitle("Subtítulos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { cerrar() } }
        }
    }
}
