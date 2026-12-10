import SwiftUI
import AVFoundation
import VLCKitSPM

struct Pista: Identifiable, Hashable {
    let id: Int32
    let nombre: String
}

/// El motor: VLC, que abre MKV y los audios AC3, E-AC3 y DTS.
@MainActor
final class Motor: ObservableObject {
    let lienzo = UIView()
    private let vlc = VLCMediaPlayer()
    private var reloj: Timer?
    private var elegidas = false
    private var jugando = 0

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
    @Published var retraso: Double = 0
    @Published var llenar = false

    /// Se llama cada pocos segundos para guardar por dónde va.
    var alAvanzar: ((Double, Double) -> Void)?

    func abrir(_ e: Enlace, desde: Double) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        lienzo.backgroundColor = .black
        let media: VLCMedia? = VLCMedia(url: e.url)
        media?.addOption(":network-caching=3000")
        if let a = e.agente { media?.addOption(":http-user-agent=\(a)") }
        if let r = e.referer { media?.addOption(":http-referrer=\(r)") }
        if desde > 0 { media?.addOption(":start-time=\(Int(desde))") }
        vlc.drawable = lienzo
        vlc.media = media
        vlc.play()
        reloj = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.mirar() }
        }
    }

    func cerrar() {
        reloj?.invalidate()
        reloj = nil
        guardarAvance()
        vlc.stop()
        vlc.drawable = nil
        UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func guardarAvance() {
        if duracion > 0 { alAvanzar?(terminado ? duracion : segundos, duracion) }
    }

    private func mirar() {
        switch vlc.state {
        case .error:
            fallo = true
            cargando = false
        case .ended:
            // Si se acaba sin haber empezado, es que el enlace no servía.
            if segundos < 5 { fallo = true } else if !terminado { terminado = true; guardarAvance() }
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
        audios = pistas(vlc.audioTrackNames, vlc.audioTrackIndexes)
        subtitulos = pistas(vlc.videoSubTitlesNames, vlc.videoSubTitlesIndexes)
        audio = vlc.currentAudioTrackIndex
        subtitulo = vlc.currentVideoSubTitleIndex
        if sonando && segundos > 0 {
            jugando += 1
            if jugando == 3 && !elegidas { elegirPistas() }
            if jugando % 20 == 0 { guardarAvance() }
        }
    }

    private func pistas(_ nombres: [Any], _ indices: [Any]) -> [Pista] {
        zip(nombres, indices).compactMap { n, i in
            guard let nombre = n as? String, let indice = i as? NSNumber else { return nil }
            return Pista(id: indice.int32Value, nombre: indice.int32Value == -1 ? "Ninguno" : nombre)
        }
    }

    /// Audio en castellano si lo hay (y subtítulos solo los forzados); si no, subtítulos en español.
    private func elegirPistas() {
        elegidas = true
        let reales = audios.filter { $0.id != -1 }
        let textos = subtitulos.filter { $0.id != -1 }
        var enEspanol = false
        if let i = Clasificador.pistaEspanola(reales.map { $0.nombre }) {
            enEspanol = true
            if reales[i].id != audio { ponerAudio(reales[i].id) }
        }
        let forzado: (Pista) -> Bool = { $0.nombre.normalizado.casa("forzad|forced") }
        let candidatos = textos.filter { forzado($0) == enEspanol }
        if let i = Clasificador.pistaEspanola(candidatos.map { $0.nombre }) {
            ponerSubtitulo(candidatos[i].id)
        } else if enEspanol {
            ponerSubtitulo(-1)
        }
    }

    func alternar() {
        if vlc.isPlaying { vlc.pause(); guardarAvance() } else { vlc.play() }
    }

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

    func ponerRetraso(_ s: Double) {
        retraso = s
        vlc.currentVideoSubTitleDelay = Int(s * 1_000_000)
    }

    /// Los subtítulos de fuera se bajan antes: VLC necesita un fichero con su extensión.
    func anadir(_ s: SubtituloExterno) async {
        guard let (datos, _) = try? await URLSession.shared.data(from: s.url) else { return }
        let ext = ["srt", "vtt", "ass", "ssa", "sub"].contains(s.url.pathExtension.lowercased()) ? s.url.pathExtension.lowercased() : "srt"
        let destino = FileManager.default.temporaryDirectory.appending(path: "\(s.id.uuidString).\(ext)")
        guard (try? datos.write(to: destino)) != nil else { return }
        _ = vlc.addPlaybackSlave(destino, type: .subtitle, enforce: true)
    }

    /// Llena la pantalla recortando los bordes, o enseña el vídeo entero.
    func alternarLlenar() {
        llenar.toggle()
        let v = vlc.videoSize, caja = lienzo.bounds.size, escala = UIScreen.main.scale
        guard llenar, v.width > 0, v.height > 0 else { vlc.scaleFactor = 0; return }
        vlc.scaleFactor = Float(max(caja.width * escala / v.width, caja.height * escala / v.height))
    }
}

struct Lienzo: UIViewRepresentable {
    let vista: UIView
    func makeUIView(context: Context) -> UIView { vista }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct ReproductorView: View {
    let pedido: Pedido
    let enlace: Enlace
    @EnvironmentObject private var almacen: Almacen
    @Environment(\.dismiss) private var cerrar
    @StateObject private var motor = Motor()
    @State private var mandos = true
    @State private var arrastre: Double?
    @State private var hoja = false
    @State private var externos: [SubtituloExterno] = []
    @State private var toque = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Lienzo(vista: motor.lienzo).ignoresSafeArea()
            gestos
            if motor.cargando && !motor.fallo { ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false) }
            if mandos { controles.transition(.opacity) }
            if motor.fallo { aviso }
        }
        .foregroundStyle(Color.white)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            girar(.landscape)
            motor.alAvanzar = { s, d in almacen.apuntar(pedido, segundos: s, duracion: d) }
            let p = almacen.avance(de: pedido)
            motor.abrir(enlace, desde: p.map { $0.terminado ? 0 : max(0, $0.segundos - 5) } ?? 0)
        }
        .onDisappear {
            motor.cerrar()
            girar(.portrait)
        }
        .onChange(of: motor.sonando) { toque += 1 }
        .onChange(of: motor.terminado) { _, fin in if fin { cerrar() } }
        .task { externos = await Addons.subtitulos(pedido, almacen.addons) }
        .task(id: toque) {
            // Los mandos se esconden solos a los cuatro segundos.
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled && arrastre == nil && motor.sonando { withAnimation { mandos = false } }
        }
        .sheet(isPresented: $hoja) { HojaPistas(motor: motor, externos: externos) }
    }

    /// Un toque enseña los mandos; dos, a los lados, saltan 10 segundos.
    private var gestos: some View {
        HStack(spacing: 0) {
            zona(-10)
            zona(10)
        }
        .ignoresSafeArea()
    }

    private func zona(_ s: Double) -> some View {
        Color.clear.contentShape(Rectangle())
            .onTapGesture(count: 2) { motor.saltar(s) }
            .onTapGesture { withAnimation { mandos.toggle() }; toque += 1 }
    }

    private var controles: some View {
        VStack {
            arriba
            Spacer()
            centro
            Spacer()
            abajo
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(Color.black.opacity(0.45).ignoresSafeArea().allowsHitTesting(false))
    }

    private var arriba: some View {
        HStack(spacing: 18) {
            boton("xmark", "Cerrar") { cerrar() }
            Text(pedido.rotulo).font(.headline).lineLimit(1)
            Spacer()
            boton("arrow.up.left.and.arrow.down.right", "Llenar la pantalla") { motor.alternarLlenar() }
            boton("captions.bubble", "Audio y subtítulos") { hoja = true }
        }
    }

    private var centro: some View {
        HStack(spacing: 56) {
            boton("gobackward.10", "Atrás 10 segundos", 34) { motor.saltar(-10) }
            boton(motor.sonando ? "pause.fill" : "play.fill", motor.sonando ? "Pausa" : "Reproducir", 48) { motor.alternar() }
            boton("goforward.10", "Adelante 10 segundos", 34) { motor.saltar(10) }
        }
    }

    private var abajo: some View {
        HStack(spacing: 12) {
            Text(hora(arrastre ?? motor.segundos))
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
            Text(hora(motor.duracion))
        }
        .font(.footnote.monospacedDigit())
    }

    private var posicion: Binding<Double> {
        Binding(get: { min(arrastre ?? motor.segundos, max(1, motor.duracion)) }, set: { arrastre = $0 })
    }

    private var aviso: some View {
        VStack(spacing: 14) {
            Text("No se puede reproducir esta fuente").font(.headline)
            Text("Prueba con otra de la lista.").foregroundStyle(Tema.texto2)
            Button("Volver") { cerrar() }.buttonStyle(.borderedProminent).tint(Tema.acento)
        }
        .padding(28)
        .background(Tema.superficie, in: RoundedRectangle(cornerRadius: 18))
    }

    private func boton(_ icono: String, _ nombre: String, _ talla: CGFloat = 20, _ accion: @escaping () -> Void) -> some View {
        Button { accion(); toque += 1 } label: {
            Image(systemName: icono).font(.system(size: talla, weight: .semibold))
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(nombre)
    }

    private func hora(_ s: Double) -> String {
        let n = Int(max(0, s))
        return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60) : String(format: "%d:%02d", n / 60, n % 60)
    }

    private func girar(_ hacia: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom == .phone,
              let escena = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        escena.requestGeometryUpdate(.iOS(interfaceOrientations: hacia)) { _ in }
    }
}

struct HojaPistas: View {
    @ObservedObject var motor: Motor
    let externos: [SubtituloExterno]
    @Environment(\.dismiss) private var cerrar

    var body: some View {
        NavigationStack {
            List {
                Section("Audio") {
                    ForEach(motor.audios.filter { $0.id != -1 }) { p in
                        fila(p.nombre, motor.audio == p.id) { motor.ponerAudio(p.id) }
                    }
                }
                Section("Subtítulos") {
                    if motor.subtitulos.isEmpty { Text("Este vídeo no trae subtítulos").foregroundStyle(.secondary) }
                    ForEach(motor.subtitulos) { p in
                        fila(p.nombre, motor.subtitulo == p.id) { motor.ponerSubtitulo(p.id) }
                    }
                    Stepper("Retraso: \(String(format: "%.1f", motor.retraso)) s",
                            value: Binding(get: { motor.retraso }, set: { motor.ponerRetraso($0) }), in: -30...30, step: 0.5)
                }
                if !externos.isEmpty {
                    Section("Subtítulos de tus addons") {
                        ForEach(Array(externos.enumerated()), id: \.element.id) { i, s in
                            fila("Español \(i + 1)", false) { Task { await motor.anadir(s) } }
                        }
                    }
                }
            }
            .navigationTitle("Audio y subtítulos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { cerrar() } }
        }
        .preferredColorScheme(.dark)
    }

    private func fila(_ nombre: String, _ elegida: Bool, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            HStack {
                Text(nombre).foregroundStyle(Color.primary)
                Spacer()
                if elegida { Image(systemName: "checkmark").foregroundStyle(Tema.acento) }
            }
        }
    }
}
