import SwiftUI
import AVFoundation
import AVKit
import StoreKit
import AuthenticationServices
import Network


class NetworkMonitor: ObservableObject {
    static let shared = NetworkMonitor()
    
    @Published var isConnected: Bool = true
    @Published var connectionType: ConnectionType = .unknown
    
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "NetworkMonitor")
    
    enum ConnectionType {
        case wifi
        case cellular
        case unknown
        case none
        
        var icon: String {
            switch self {
            case .wifi: return "wifi"
            case .cellular: return "antenna.radiowaves.left.and.right"
            case .unknown: return "network"
            case .none: return "wifi.slash"
            }
        }
    }
    
    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                self?.isConnected = path.status == .satisfied
                
                if path.usesInterfaceType(.wifi) {
                    self?.connectionType = .wifi
                } else if path.usesInterfaceType(.cellular) {
                    self?.connectionType = .cellular
                } else if path.status == .satisfied {
                    self?.connectionType = .unknown
                } else {
                    self?.connectionType = .none
                }
            }
        }
        monitor.start(queue: queue)
    }
    
    deinit {
        monitor.cancel()
    }
}

// MARK: - Glass Morphism Modifier
struct GlassMorphismModifier: ViewModifier {
    var cornerRadius: CGFloat = 20
    var opacity: Double = 0.7
    
    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(.ultraThinMaterial)
                    
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.25),
                                    Color.white.opacity(0.1)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .stroke(Color.white.opacity(0.3), lineWidth: 1)
                }
            )
            .shadow(color: Color.black.opacity(0.1), radius: 10, x: 0, y: 5)
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 20, opacity: Double = 0.7) -> some View {
        self.modifier(GlassMorphismModifier(cornerRadius: cornerRadius, opacity: opacity))
    }
}


// MARK: - Glass Button Style
struct GlassButtonStyle: ButtonStyle {
    let isDisabled: Bool
    let color: Color
    
    init(isDisabled: Bool = false, color: Color = .blue) {
        self.isDisabled = isDisabled
        self.color = color
    }
    
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 15)
                        .fill(.ultraThinMaterial)
                    
                    RoundedRectangle(cornerRadius: 15)
                        .fill(
                            isDisabled ?
                            Color.gray.opacity(0.2) :
                            color.opacity(0.3)
                        )
                    
                    RoundedRectangle(cornerRadius: 15)
                        .stroke(
                            isDisabled ?
                            Color.gray.opacity(0.3) :
                            color.opacity(0.5),
                            lineWidth: 1
                        )
                }
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
// MARK: - Activity View Controller
struct ActivityViewController: UIViewControllerRepresentable {
    let activityItems: [Any]
    let applicationActivities: [UIActivity]?
    
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(
            activityItems: activityItems,
            applicationActivities: applicationActivities
        )
        return controller
    }
    
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct FullScreenVideoPlayer: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = false
        controller.videoGravity = .resizeAspectFill
        controller.allowsPictureInPicturePlayback = false
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}
}


// MARK: - Device Detection
enum DeviceType {
    case iPhone
    case iPad
    
    static var current: DeviceType {
        return UIDevice.current.userInterfaceIdiom == .pad ? .iPad : .iPhone
    }
}


// MARK: - AppRootView
struct AppRootView: View {
    @State private var showingSplash = true
    @State private var isCheckingSubscription = false
    @State private var showingPaywall = false

    @StateObject private var playerManager = VideoPlayerManager()
    @StateObject private var storiesManager = StoriesManager()
    @StateObject private var settingsManager = SettingsManager()
    @StateObject private var promptsManager = PromptsManager()
    @StateObject private var subscriptionManager = SubscriptionStatusManager()

    var body: some View {
        ZStack {
            // 0. Main content
            ContentView(
                storiesManager: storiesManager,
                settingsManager: settingsManager,
                promptsManager: promptsManager,
                subscriptionManager: subscriptionManager
            )
            .opacity(!showingSplash && !isCheckingSubscription && !showingPaywall ? 1 : 0)

            // 1. Checking overlay
            if isCheckingSubscription {
                checkingView
                    .transition(.opacity)
                    .zIndex(1)
            }

            // 2. Paywall overlay
            if showingPaywall {
                PaywallView(
                    statusManager: subscriptionManager,
                    isPresented: $showingPaywall
                )
                .transition(.opacity)
                .zIndex(2)
            }

            // 3. Splash
            if showingSplash {
                VideoSplashView(
                    playerManager: playerManager,
                    onFinished: {
                        print("✅ [AppRootView] Splash finished callback")
                        withAnimation(.easeInOut(duration: 0.5)) {
                            showingSplash = false
                        }
                    }
                )
                .transition(.opacity)
                .zIndex(3)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: showingSplash)
        .animation(.easeInOut(duration: 0.3), value: isCheckingSubscription)
        .animation(.easeInOut(duration: 0.3), value: showingPaywall)
        .onAppear {
            print("🚀 [AppRootView] onAppear, showingSplash=\(showingSplash)")
        }
        .onChange(of: showingSplash) { newValue in
            print("🔄 [AppRootView] showingSplash changed to: \(newValue)")
            if !newValue {
                print("✅ Splash finished, checking subscription...")
                playerManager.cleanup()
                Task {
                    await checkSubscriptionAndShowPaywall()
                }
            }
        }
        .onChange(of: subscriptionManager.hasActiveSubscription) { hasSubscription in
            if hasSubscription && showingPaywall {
                print("✅ Subscription activated - closing paywall")
                withAnimation { showingPaywall = false }
            } else if !hasSubscription && !showingPaywall && !showingSplash && !isCheckingSubscription {
                print("⚠️ Subscription expired - showing paywall")
                withAnimation { showingPaywall = true }
            }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: NSNotification.Name("ShowPaywall")
        )) { _ in
            withAnimation { showingPaywall = true }
        }
    }

    private var checkingView: some View {
        VStack(spacing: 20) {
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle())
                .scaleEffect(1.5)

            Text(String(localized: "checking_subscription"))
                .font(.headline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(
                gradient: Gradient(colors: [
                    Color(red: 0.95, green: 0.97, blue: 1.0),
                    Color.white
                ]),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
    }

    private func checkSubscriptionAndShowPaywall() async {
        print("🚀 Starting subscription check")

        await MainActor.run {
            isCheckingSubscription = true
        }

        // Таймаут 8 секунд — если StoreKit завис, не ждём вечно
        let checkTask = Task {
            await subscriptionManager.loadProducts()
            await subscriptionManager.checkSubscriptionStatus()
        }

        let timeoutTask = Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            checkTask.cancel()
        }

        await checkTask.value
        timeoutTask.cancel()

        await MainActor.run {
            isCheckingSubscription = false

            if !subscriptionManager.hasActiveSubscription {
                print("⚠️ No active subscription - showing paywall")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    withAnimation { showingPaywall = true }
                }
            } else {
                print("✅ Active subscription found - showing main app")
            }
        }
    }
}


// MARK: - VideoSplashView
struct VideoSplashView: View {
    @ObservedObject var playerManager: VideoPlayerManager
    let onFinished: () -> Void
    
    @State private var videoFailed = false
    @State private var hasSetup = false
    @State private var isPlayerReady = false

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            if isPlayerReady, let player = playerManager.player, !videoFailed {
                FullScreenVideoPlayer(player: player)
                    .ignoresSafeArea()
            } else {
                VStack(spacing: 20) {
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: 100))
                        .foregroundColor(.white)
                        .opacity(0.9)

                    Text("OnceUponAI")
                        .font(.largeTitle)
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                    
                    Text(String(localized: "creating_stories"))
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.8))

                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(1.5)
                }
            }
        }
        .onAppear {
            print("🎬 [VideoSplashView] onAppear")
            guard !hasSetup else { return }
            hasSetup = true
            setupPlayer()
        }
    }

    private func setupPlayer() {
        print("🎬 [VideoSplashView] setupPlayer() START")
        
        playerManager.onFinished = { [self] in
            print("🎬 [VideoSplashView] Video finished - calling onFinished callback")
            onFinished()
        }
        
        playerManager.onReady = { [self] in
            print("🎬 [VideoSplashView] Player ready - updating UI")
            DispatchQueue.main.async {
                isPlayerReady = true
            }
        }

        let videoFileName = DeviceType.current == .iPad ? "splash_video_ipad" : "splash_video_iphone"

        guard let videoURL = Bundle.main.url(forResource: videoFileName, withExtension: "mp4") else {
            print("❌ [VideoSplashView] Video NOT FOUND: \(videoFileName).mp4")
            videoFailed = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                onFinished()
            }
            return
        }

        playerManager.setup(url: videoURL)
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            playerManager.play()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
            if playerManager.player != nil && !playerManager.hasFinished {
                onFinished()
            }
        }
    }
}


// MARK: - VideoPlayerManager
class VideoPlayerManager: NSObject, ObservableObject {
    var player: AVPlayer?
    var onFinished: (() -> Void)?
    var onReady: (() -> Void)?
    private(set) var hasFinished = false
    private var statusObserver: NSKeyValueObservation?

    override init() {
        super.init()
    }

    deinit {
        cleanup()
    }

    func setup(url: URL) {
        guard player == nil else { return }

        hasFinished = false
        setupAudioSession()

        let playerItem = AVPlayerItem(url: url)
        let newPlayer = AVPlayer(playerItem: playerItem)
        newPlayer.isMuted = false
        newPlayer.volume = 1.0
        newPlayer.automaticallyWaitsToMinimizeStalling = false
        
        self.player = newPlayer

        statusObserver = playerItem.observe(\.status, options: [.new]) { [weak self] item, _ in
            DispatchQueue.main.async {
                switch item.status {
                case .readyToPlay:
                    self?.onReady?()
                case .failed:
                    self?.hasFinished = true
                    self?.onFinished?()
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        NotificationCenter.default.addObserver(
            self, selector: #selector(playerFinished),
            name: .AVPlayerItemDidPlayToEndTime, object: playerItem
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(playerFailed),
            name: .AVPlayerItemFailedToPlayToEndTime, object: playerItem
        )
    }

    func play() {
        guard !hasFinished, let player = player else { return }
        player.seek(to: .zero)
        player.play()
    }

    func cleanup() {
        statusObserver?.invalidate()
        statusObserver = nil
        
        if let item = player?.currentItem {
            NotificationCenter.default.removeObserver(self, name: .AVPlayerItemDidPlayToEndTime, object: item)
            NotificationCenter.default.removeObserver(self, name: .AVPlayerItemFailedToPlayToEndTime, object: item)
        }
        
        player?.pause()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    
    private func setupAudioSession() {
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playback, mode: .moviePlayback, options: [])
            try audioSession.setActive(true, options: [])
        } catch {
            print("❌ Audio session error: \(error.localizedDescription)")
        }
    }

    @objc private func playerFinished() {
        guard !hasFinished else { return }
        hasFinished = true
        DispatchQueue.main.async { self.onFinished?() }
    }

    @objc private func playerFailed(notification: Notification) {
        guard !hasFinished else { return }
        hasFinished = true
        DispatchQueue.main.async { self.onFinished?() }
    }
}


// MARK: - Speech Manager
class SpeechManager: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var isReading = false
    private var synthesizer = AVSpeechSynthesizer()
    
    override init() {
        super.init()
        synthesizer.delegate = self
        
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("Error setting up audio session: \(error)")
        }
    }
    
    func startReading(text: String, language: String) {
        guard !text.isEmpty else { return }
        if synthesizer.isSpeaking { stopReading() }
        
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language) ?? AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.8
        utterance.pitchMultiplier = 1.1
        utterance.volume = 1.0
        
        synthesizer.speak(utterance)
        isReading = true
    }
    
    func stopReading() {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        isReading = false
    }
    
    func pauseReading() {
        if synthesizer.isSpeaking && !synthesizer.isPaused {
            synthesizer.pauseSpeaking(at: .immediate)
        }
    }
    
    func resumeReading() {
        if synthesizer.isPaused { synthesizer.continueSpeaking() }
    }
    
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.isReading = true }
    }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.isReading = false }
    }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.isReading = false }
    }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didPause utterance: AVSpeechUtterance) {}
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didContinue utterance: AVSpeechUtterance) {}
}

extension String {
    var localized: String {
        return NSLocalizedString(self, comment: "")
    }
}

// MARK: - Keyboard Toolbar
struct KeyboardToolbar: View {
    let focusedField: MainView.FocusedField?
    let onFieldChange: (MainView.FocusedField?) -> Void
    
    var body: some View {
        HStack {
            Button(String(localized: "Back")) {
                withAnimation {
                    switch focusedField {
                    case .age: onFieldChange(.name)
                    case .topic: onFieldChange(.age)
                    default: break
                    }
                }
            }
            .disabled(focusedField == .name)
            .foregroundColor(focusedField == .name ? .secondary : .blue)
            
            Spacer()
            
            Button(String(localized: "Next")) {
                withAnimation {
                    switch focusedField {
                    case .name: onFieldChange(.age)
                    case .age: onFieldChange(.topic)
                    default: onFieldChange(nil)
                    }
                }
            }
            .disabled(focusedField == .topic)
            .foregroundColor(focusedField == .topic ? .secondary : .blue)
            
            Spacer()
            
            Button(String(localized: "Ready")) {
                withAnimation { onFieldChange(nil) }
            }
            .foregroundColor(.blue)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(.systemGray6))
    }
}

// MARK: - Language Model
struct Language: Identifiable, Codable {
    var id = UUID()
    let code: String
    let name: String
    let flag: String
    let speechLanguage: String
    
    static let supportedLanguages = [
        Language(code: "en", name: "English", flag: "🇺🇸", speechLanguage: "en-US"),
        Language(code: "ru", name: "Русский", flag: "🇷🇺", speechLanguage: "ru-RU"),
        Language(code: "es", name: "Español", flag: "🇪🇸", speechLanguage: "es-ES"),
        Language(code: "fr", name: "Français", flag: "🇫🇷", speechLanguage: "fr-FR"),
        Language(code: "de", name: "Deutsch", flag: "🇩🇪", speechLanguage: "de-DE"),
        Language(code: "it", name: "Italiano", flag: "🇮🇹", speechLanguage: "it-IT"),
        Language(code: "zh", name: "中文", flag: "🇨🇳", speechLanguage: "zh-CN"),
        Language(code: "ja", name: "日本語", flag: "🇯🇵", speechLanguage: "ja-JP"),
        Language(code: "uk", name: "Українська", flag: "🇺🇦", speechLanguage: "uk-UA"),
        Language(code: "ar", name: "العربية", flag: "🇸🇦", speechLanguage: "ar-SA")
    ]
}

// MARK: - Prompt Template Model
struct PromptTemplate: Codable {
    let language: String
    let template: String
    let maxWords: Int
    let temperature: Double
}

// MARK: - Prompts Manager
class PromptsManager: ObservableObject {
    @Published var prompts: [String: PromptTemplate] = [:]
    private let promptsFileName = "story_prompts"
    
    init() { loadPrompts() }
    
    private func loadPrompts() {
        if let path = Bundle.main.path(forResource: promptsFileName, ofType: "json"),
           let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
            loadPromptsFromData(data)
        } else {
            createDefaultPrompts()
        }
    }
    
    private func loadPromptsFromData(_ data: Data) {
        do {
            let decoder = JSONDecoder()
            let promptsDict = try decoder.decode([String: PromptTemplate].self, from: data)
            self.prompts = promptsDict
        } catch {
            print("Error loading prompts: \(error)")
            createDefaultPrompts()
        }
    }
    
    private func createDefaultPrompts() {
        prompts = [
            "en": PromptTemplate(
                language: "en",
                template: """
                Create a kind and educational fairy tale for a child named {childName}, who is {childAge} years old.
                Story topic: {topic}.
                
                Requirements:
                - The story should be appropriate for age {childAge}
                - Include the child's name {childName} as the main character
                - The story should contain positive values and morals
                - Story length should be approximately {maxWords} words
                - Use simple and understandable language
                - The story should be engaging and captivating
                - Write the story in English
                """,
                maxWords: 1250,
                temperature: 0.8
            ),
            "zh": PromptTemplate(
                language: "zh",
                template: """
                为一个名叫{childName}、{childAge}岁的孩子创作一个善良且富有教育意义的童话故事。
                故事主题：{topic}。
                
                要求：
                - 故事应该适合{childAge}岁的年龄
                - 将孩子的名字{childName}作为主角
                - 故事应该包含积极的价值观和道德
                - 故事长度应该大约{maxWords}字
                - 使用简单易懂的语言
                - 故事应该引人入胜
                - 用中文写故事
                """,
                maxWords: 1250,
                temperature: 0.8
            ),
            "ja": PromptTemplate(
                language: "ja",
                template: """
                {childName}という名前の{childAge}歳の子供のために、優しくて教育的な童話を作ってください。
                物語のテーマ：{topic}。
                
                要件：
                - 物語は{childAge}歳の年齢に適している必要があります
                - 子供の名前{childName}を主人公として含めてください
                - 物語には前向きな価値観と道徳が含まれている必要があります
                - 物語の長さは約{maxWords}文字である必要があります
                - シンプルで理解しやすい言葉を使ってください
                - 物語は魅力的で心をつかむものである必要があります
                - 日本語で物語を書いてください
                """,
                maxWords: 1250,
                temperature: 0.8
            ),
            "ru": PromptTemplate(
                language: "ru",
                template: """
                Создай добрую и поучительную сказку для ребенка по имени {childName}, которому {childAge} лет.
                Тема сказки: {topic}.
                
                Требования:
                - Сказка должна быть подходящей для возраста {childAge} лет
                - Включи имя ребенка {childName} как главного героя
                - Сказка должна содержать позитивные ценности и мораль
                - Длина сказки должна быть примерно {maxWords} слов
                - Используй простой и понятный язык
                - Сказка должна быть увлекательной и захватывающей
                - Напиши сказку на русском языке
                """,
                maxWords: 1250,
                temperature: 0.8
            ),
            "es": PromptTemplate(
                language: "es",
                template: """
                Crea un cuento de hadas amable y educativo para un niño llamado {childName}, que tiene {childAge} años.
                Tema del cuento: {topic}.
                
                Requisitos:
                - El cuento debe ser apropiado para la edad de {childAge} años
                - Incluye el nombre del niño {childName} como el personaje principal
                - El cuento debe contener valores positivos y moral
                - La longitud del cuento debe ser aproximadamente {maxWords} palabras
                - Usa un lenguaje simple y comprensible
                - El cuento debe ser atractivo y cautivador
                - Escribe el cuento en español
                """,
                maxWords: 1250,
                temperature: 0.8
            ),
            "fr": PromptTemplate(
                language: "fr",
                template: """
                Crée un conte de fées bienveillant et éducatif pour un enfant nommé {childName}, qui a {childAge} ans.
                Sujet du conte : {topic}.
                
                Exigences :
                - Le conte doit être approprié pour l'âge de {childAge} ans
                - Inclus le nom de l'enfant {childName} comme personnage principal
                - Le conte doit contenir des valeurs positives et une morale
                - La longueur du conte doit être d'environ {maxWords} mots
                - Utilise un langage simple et compréhensible
                - Le conte doit être engageant et captivant
                - Écris le conte en français
                """,
                maxWords: 1250,
                temperature: 0.8
            ),
            "de": PromptTemplate(
                language: "de",
                template: """
                Erstelle ein freundliches und lehrreiches Märchen für ein Kind namens {childName}, das {childAge} Jahre alt ist.
                Märchenthema: {topic}.
                
                Anforderungen:
                - Das Märchen sollte für das Alter von {childAge} Jahren geeignet sein
                - Füge den Namen des Kindes {childName} als Hauptfigur ein
                - Das Märchen sollte positive Werte und Moral enthalten
                - Die Märchenlänge sollte etwa {maxWords} Wörter betragen
                - Verwende eine einfache und verständliche Sprache
                - Das Märchen sollte spannend und fesselnd sein
                - Schreibe das Märchen auf Deutsch
                """,
                maxWords: 1250,
                temperature: 0.8
            ),
            "it": PromptTemplate(
                language: "it",
                template: """
                Crea una favola gentile ed educativa per un bambino di nome {childName}, che ha {childAge} anni.
                Argomento della favola: {topic}.
                
                Requisiti:
                - La favola deve essere appropriata per l'età di {childAge} anni
                - Includi il nome del bambino {childName} come personaggio principale
                - La favola deve contenere valori positivi e morale
                - La lunghezza della favola dovrebbe essere di circa {maxWords} parole
                - Usa un linguaggio semplice e comprensibile
                - La favola deve essere coinvolgente e accattivante
                - Scrivi la favola in italiano
                """,
                maxWords: 1250,
                temperature: 0.8
            ),
            "uk" : PromptTemplate(
                language: "uk",
                template: """
                Створи добру і повчальну казку для дитини на ім'я {childName}, якій {childAge} років. 
                Тема казки: {topic}. 

                Вимоги: 
                - Казка має бути придатною для віку {childAge} років 
                - Включи ім'я дитини {childName} як головного героя 
                - Казка має містити позитивні цінності та мораль 
                - Довжина казки має бути приблизно {maxWords} слів 
                - Використовуй просту та зрозумілу мову 
                - Казка має бути цікавою та захоплюючою 
                - Напиши казку українською мовою
                """,
                maxWords: 1250,
                temperature: 0.8
            ),
            "ar": PromptTemplate(
                language: "ar",
                template: """
                أنشئ حكاية خيالية لطيفة وتعليمية لطفل يُدعى {childName}، عمره {childAge} سنة.
                موضوع الحكاية: {topic}.

                المتطلبات:
                - يجب أن تكون الحكاية مناسبة لعمر {childAge} سنة
                - اجعل اسم الطفل {childName} الشخصية الرئيسية
                - يجب أن تحتوي الحكاية على قيم إيجابية وأخلاق حميدة
                - يجب أن يكون طول الحكاية حوالي {maxWords} كلمة
                - استخدم لغة بسيطة ومفهومة
                - يجب أن تكون الحكاية جذابة ومثيرة للاهتمام
                - اكتب الحكاية باللغة العربية فقط
                - يجب استخدام اللغة العربية الفصحى المبسطة
                """,
                maxWords: 1250,
                temperature: 0.8
            )
        ]
        savePromptsToFile()
    }
    
    func getPromptTemplate(for languageCode: String) -> PromptTemplate? {
        return prompts[languageCode]
    }
    
    func updatePromptTemplate(_ template: PromptTemplate, for languageCode: String) {
        prompts[languageCode] = template
        savePromptsToFile()
    }
    
    private func savePromptsToFile() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .prettyPrinted
            let data = try encoder.encode(prompts)
            if let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                let fileURL = documentsDirectory.appendingPathComponent("\(promptsFileName).json")
                try data.write(to: fileURL)
            }
        } catch {
            print("Error saving prompts: \(error)")
        }
    }
    
    func createPromptString(template: PromptTemplate, childName: String, childAge: String, topic: String) -> String {
        return template.template
            .replacingOccurrences(of: "{childName}", with: childName)
            .replacingOccurrences(of: "{childAge}", with: childAge)
            .replacingOccurrences(of: "{topic}", with: topic)
            .replacingOccurrences(of: "{maxWords}", with: String(template.maxWords))
    }
}

// MARK: - Story Model
struct Story: Identifiable, Codable {
    var id = UUID()
    let title: String
    let content: String
    let date: String
    let childName: String
    let childAge: String
    let topic: String
    let languageCode: String
    var coverImageData: Data?
    
    init(title: String, content: String, date: String, childName: String = "", childAge: String = "", topic: String = "", languageCode: String = "en", coverImageData: Data? = nil) {
        self.title = title
        self.content = content
        self.date = date
        self.childName = childName
        self.childAge = childAge
        self.topic = topic
        self.languageCode = languageCode
        self.coverImageData = coverImageData
    }
}

// MARK: - Image Generation Manager
class ImageGenerationManager: ObservableObject {
    @Published var isGenerating = false
    
    func generateCoverImage(for story: Story) async throws -> Data {
        await MainActor.run { isGenerating = true }
        defer {
            Task { @MainActor in isGenerating = false }
        }
        
        let prompt = createImagePrompt(topic: story.topic, childName: story.childName, languageCode: story.languageCode)
        let encodedPrompt = prompt.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        let urlString = "https://image.pollinations.ai/prompt/\(encodedPrompt)?width=512&height=640&model=flux&enhance=true&nologo=true"
        
        guard let url = URL(string: urlString) else { throw ImageGenerationError.invalidURL }
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 60
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw ImageGenerationError.invalidResponse
        }
        guard let _ = UIImage(data: data) else { throw ImageGenerationError.invalidImageData }
        
        return data
    }
    
    private func createImagePrompt(topic: String, childName: String, languageCode: String) -> String {
        return """
        children's storybook cover illustration, fairy tale about \(topic), \
        magical whimsical cartoon style, colorful vibrant happy scene, \
        cute friendly characters, fantasy adventure for kids, \
        professional book cover art, no text on image, \
        digital painting, high quality, safe for children
        """
    }
}

enum ImageGenerationError: Error, LocalizedError {
    case invalidResponse
    case generationFailed
    case invalidURL
    case invalidImageData
    
    var errorDescription: String? {
        switch self {
        case .invalidResponse: return String(localized: "img_error_invalid_response")
        case .generationFailed: return String(localized: "img_error_generation_failed")
        case .invalidURL: return String(localized: "img_error_invalid_url")
        case .invalidImageData: return String(localized: "img_error_invalid_data")
        }
    }
}

// MARK: - Settings Manager
class SettingsManager: ObservableObject {
    @Published var selectedLanguage: Language
    private let selectedLanguageKey = "SelectedLanguage"
    
    init() {
        if let savedLanguageCode = UserDefaults.standard.string(forKey: selectedLanguageKey),
           let language = Language.supportedLanguages.first(where: { $0.code == savedLanguageCode }) {
            self.selectedLanguage = language
        } else {
            self.selectedLanguage = Language.supportedLanguages[0]
        }
    }
    
    func setLanguage(_ language: Language) {
        selectedLanguage = language
        UserDefaults.standard.set(language.code, forKey: selectedLanguageKey)
    }
}

// MARK: - Stories Manager
class StoriesManager: ObservableObject {
    @Published var stories: [Story] = []
    private let userDefaultsKey = "SavedStories"
    
    init() { loadStories() }
    
    func saveStory(_ story: Story) {
        stories.insert(story, at: 0)
        saveStories()
    }
    
    func deleteStory(_ story: Story) {
        stories.removeAll { $0.id == story.id }
        saveStories()
    }
    
    private func saveStories() {
        if let encoded = try? JSONEncoder().encode(stories) {
            UserDefaults.standard.set(encoded, forKey: userDefaultsKey)
        }
    }

    private func loadStories() {
        if let data = UserDefaults.standard.data(forKey: userDefaultsKey),
           let decoded = try? JSONDecoder().decode([Story].self, from: data) {
            stories = decoded
        } else {
            stories = [
                Story(title: String(localized: "welcome_title"),
                     content: String(localized: "welcome_lib"),
                     date: getCurrentDateString(),
                     languageCode: "en")
            ]
        }
    }
    
    private func getCurrentDateString() -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .long
        formatter.locale = Locale(identifier: "en_EN")
        return formatter.string(from: Date())
    }
}

// MARK: - Language Selector View
struct LanguageSelectorView: View {
    @ObservedObject var settingsManager: SettingsManager
    @Binding var isPresented: Bool
    let isLandscape: Bool
    
    var body: some View {
        NavigationView {
            GeometryReader { geometry in
                ZStack {
                    LinearGradient(
                        gradient: Gradient(colors: [
                            Color(red: 0.95, green: 0.97, blue: 1.0),
                            Color.white
                        ]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .ignoresSafeArea()
                    
                    VStack(spacing: isLandscape ? 15 : 20) {
                        Text(String(localized: "Select story language"))
                            .multilineTextAlignment(.center)
                        //Text("Select Language")
                            .font(isLandscape ? .title2 : .largeTitle)
                            .fontWeight(.bold)
                            .padding(.top, isLandscape ? 10 : 20)
                        
                        ScrollView {
                            LazyVGrid(columns: [
                                GridItem(.flexible(), spacing: 15),
                                GridItem(.flexible(), spacing: 15),
                                GridItem(.flexible(), spacing: 15)
                            ], spacing: isLandscape ? 12 : 15) {
                                ForEach(Language.supportedLanguages) { language in
                                    Button(action: {
                                        settingsManager.setLanguage(language)
                                        isPresented = false
                                    }) {
                                        VStack(spacing: isLandscape ? 6 : 8) {
                                            Text(language.flag)
                                                .font(.system(size: isLandscape ? 32 : 40))
                                            Text(language.name)
                                                .font(isLandscape ? .subheadline : .headline)
                                                .foregroundColor(.primary)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(isLandscape ? 12 : 16)
                                    }
                                    .glassCard()
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 20)
                                            .stroke(
                                                settingsManager.selectedLanguage.code == language.code ?
                                                Color.blue : Color.clear,
                                                lineWidth: 2
                                            )
                                    )
                                    .buttonStyle(PlainButtonStyle())
                                }
                            }
                            .padding(.horizontal, isLandscape ? 30 : 20)
                        }
                        Spacer(minLength: 10)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(String(localized: "done_button")) { isPresented = false }
                }
            }
        }
    }
}


// MARK: - ContentView
struct ContentView: View {
    @State private var selectedView: MenuOption = .main
    @State private var showMenu = false
    @State private var orientation = UIDeviceOrientation.unknown
    
    @ObservedObject var storiesManager: StoriesManager
    @ObservedObject var settingsManager: SettingsManager
    @ObservedObject var promptsManager: PromptsManager
    @ObservedObject var subscriptionManager: SubscriptionStatusManager
    
    var body: some View {
        GeometryReader { geometry in
            let isLandscape = geometry.size.width > geometry.size.height
            let menuWidth = isLandscape ? min(geometry.size.width * 0.4, 350) : geometry.size.width * 0.75
            
            ZStack(alignment: .leading) {
                Group {
                    switch selectedView {
                    case .main:
                        MainView(
                            showMenu: $showMenu,
                            isLandscape: isLandscape,
                            storiesManager: storiesManager,
                            settingsManager: settingsManager,
                            promptsManager: promptsManager,
                            subscriptionManager: subscriptionManager
                        )
                    case .stories:
                        StoriesView(showMenu: $showMenu, isLandscape: isLandscape, storiesManager: storiesManager)
                    case .subscription:
                        // ✅ Now passing showMenu binding instead of using dismiss
                        SubscriptionView(
                            statusManager: subscriptionManager,
                            showMenu: $showMenu,
                            isLandscape: isLandscape
                        )
                    case .about:
                        AboutView(
                            showMenu: $showMenu,
                            isLandscape: isLandscape,
                            subscriptionManager: subscriptionManager
                        )
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .offset(x: showMenu ? menuWidth : 0)
                .disabled(showMenu)
                .id(selectedView)
                .animation(.spring(response: 0.4, dampingFraction: 0.8), value: showMenu)
                
                if showMenu {
                    Color.black.opacity(0.3)
                        .ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                showMenu = false
                            }
                        }
                        .offset(x: menuWidth)
                }
                
                if showMenu {
                    SideMenuView(
                        selectedView: $selectedView,
                        showMenu: $showMenu,
                        isLandscape: isLandscape
                    )
                    .frame(width: menuWidth, height: geometry.size.height)
                    .position(x: menuWidth / 2, y: geometry.size.height / 2)
                    .transition(.move(edge: .leading))
                }
            }
            .navigationBarHidden(true)
            .gesture(
                DragGesture()
                    .onEnded { gesture in
                        if gesture.translation.width > 100 && !showMenu {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { showMenu = true }
                        } else if gesture.translation.width < -100 && showMenu {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { showMenu = false }
                        }
                    }
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            orientation = UIDevice.current.orientation
        }
    }
}

// MARK: - PaywallView
struct PaywallView: View {
    @ObservedObject var statusManager: SubscriptionStatusManager
    @Binding var isPresented: Bool
    @State private var isProcessing = false
    @State private var errorMessage: String?
    @State private var showingError = false
    
    var body: some View {
        GeometryReader { geometry in
            let isLandscape = geometry.size.width > geometry.size.height
            
            ZStack {
                LinearGradient(
                    gradient: Gradient(colors: [
                        Color(red: 0.95, green: 0.97, blue: 1.0),
                        Color.white
                    ]),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()
                
                ScrollView {
                    VStack(spacing: 30) {
                        Spacer(minLength: 40)
                        
                        VStack(spacing: 15) {
                            Image(systemName: "crown.fill")
                                .font(.system(size: 80))
                                .foregroundColor(.yellow)
                                .shadow(color: .yellow.opacity(0.3), radius: 10)
                            
                            Text(String(localized: "unlock_premium"))
                                .font(.system(size: 36, weight: .bold))
                                .foregroundColor(.primary)
                            
                            Text(String(localized: "paywall_subtitle"))
                                .font(.title3)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                        }
                        
                        VStack(alignment: .leading, spacing: 20) {
                            PaywallFeatureRow(icon: "sparkles", title: String(localized: "feature_unlimited_title"), description: String(localized: "paywall_feature_unlimited_desc"))
                            PaywallFeatureRow(icon: "photo", title: String(localized: "feature_cover_title"), description: String(localized: "paywall_feature_cover_desc"))
                            PaywallFeatureRow(icon: "speaker.wave.2", title: String(localized: "feature_tts_title"), description: String(localized: "paywall_feature_tts_desc"))
                            PaywallFeatureRow(icon: "square.and.arrow.down", title: String(localized: "feature_save_title"), description: String(localized: "paywall_feature_save_desc"))
                        }
                        .padding()
                        .glassCard()
                        
                        if statusManager.isLoadingProducts {
                            ProgressView(String(localized: "loading_subscriptions"))
                                .padding()
                        } else if statusManager.availableProducts.isEmpty {
                            VStack(spacing: 15) {
                                Text(String(localized: "failed_load_subscriptions"))
                                    .font(.headline)
                                    .foregroundColor(.red)
                                Button(String(localized: "retry_button")) {
                                    Task { await statusManager.loadProducts() }
                                }
                                .buttonStyle(GlassButtonStyle(color: .blue))
                            }
                            .padding()
                        } else {
                            VStack(spacing: 15) {
                                ForEach(statusManager.availableProducts, id: \.id) { product in
                                    SubscriptionProductCard(
                                        product: product,
                                        isActive: false,
                                        isProcessing: isProcessing
                                    ) { purchaseProduct(product) }
                                }
                            }
                        }
                        
                        Button(action: restorePurchases) {
                            Text(String(localized: "restore_purchases"))
                                .font(.subheadline)
                                .foregroundColor(.blue)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GlassButtonStyle(color: .gray))
                        .disabled(isProcessing)
                        .padding(.horizontal)
                        
                        VStack(spacing: 8) {
                            Text(String(localized: "auto_renewable_text"))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            HStack(spacing: 15) {
                                Button(String(localized: "terms_of_service")) {
                                    if let url = URL(string: "https://lagra2105.github.io/onceuponai-legal/terms-of-service.html") {
                                        UIApplication.shared.open(url)
                                    }
                                }
                                .font(.caption2).foregroundColor(.blue)
                                
                                Button(String(localized: "privacy_policy")) {
                                    if let url = URL(string: "https://lagra2105.github.io/onceuponai-legal/privacy-policy.html") {
                                        UIApplication.shared.open(url)
                                    }
                                }
                                .font(.caption2).foregroundColor(.blue)
                            }
                        }
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                        
                        Spacer(minLength: 20)
                    }
                    .padding(20)
                }
                
                if isProcessing {
                    Color.black.opacity(0.4).ignoresSafeArea()
                    VStack(spacing: 20) {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            .scaleEffect(1.5)
                        Text(String(localized: "processing"))
                            .foregroundColor(.white)
                            .font(.headline)
                    }
                    .padding(40)
                    .glassCard()
                }
            }
        }
        .alert("Error", isPresented: $showingError) {
            Button(String(localized: "ok_button")) { }
        } message: {
            if let error = errorMessage { Text(error) }
        }
        .interactiveDismissDisabled(true)
    }
    
    private func purchaseProduct(_ product: Product) {
        isProcessing = true
        errorMessage = nil
        Task {
            do {
                try await statusManager.purchase(product)
                await MainActor.run {
                    isProcessing = false
                    if statusManager.hasActiveSubscription { isPresented = false }
                }
            } catch {
                await MainActor.run {
                    isProcessing = false
                    errorMessage = error.localizedDescription
                    showingError = true
                }
            }
        }
    }
    
    private func restorePurchases() {
        isProcessing = true
        errorMessage = nil
        Task {
            do {
                try await statusManager.restorePurchases()
                await MainActor.run {
                    isProcessing = false
                    if statusManager.hasActiveSubscription {
                        isPresented = false
                    } else {
                        errorMessage = String(localized: "no_active_subscriptions_found")
                        showingError = true
                    }
                }
            } catch {
                await MainActor.run {
                    isProcessing = false
                    errorMessage = error.localizedDescription
                    showingError = true
                }
            }
        }
    }
}

// MARK: - Paywall Feature Row
struct PaywallFeatureRow: View {
    let icon: String
    let title: String
    let description: String
    
    var body: some View {
        HStack(alignment: .top, spacing: 15) {
            ZStack {
                Circle()
                    .fill(Color.blue.opacity(0.1))
                    .frame(width: 50, height: 50)
                Image(systemName: icon)
                    .font(.system(size: 24))
                    .foregroundColor(.blue)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundColor(.primary)
                Text(description).font(.subheadline).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
    }
}

// MARK: - Main View
struct MainView: View {
    @Binding var showMenu: Bool
    let isLandscape: Bool
    @ObservedObject var storiesManager: StoriesManager
    @ObservedObject var settingsManager: SettingsManager
    @ObservedObject var promptsManager: PromptsManager
    @ObservedObject var subscriptionManager: SubscriptionStatusManager
    @StateObject private var networkMonitor = NetworkMonitor.shared
    
    @State private var childName = ""
    @State private var childAge = ""
    @State private var fairyTaleTopic = ""
    @State private var generatedFairyTale = ""
    @State private var isGenerating = false
    @State private var showingSaveAlert = false
    @State private var saveAlertMessage = ""
    @State private var showingLanguageSelector = false
    @StateObject private var imageGenerator = ImageGenerationManager()
    @State private var isGeneratingCover = false
    @StateObject private var speechManager = SpeechManager()
    @FocusState private var focusedField: FocusedField?
    
    //private let apiKey = //"sk-proj-xFdZgO0WRBprIAgpZuNmtImiweUWxNhC7n-ivsyWjmcwIs-hBJpBTwhzm2Ct3BKLYvtCw18s0QT3B//lbkFJFYIUDAtDy1pY0vmKCzGT3rBB1oBOrQgrncxTkqfwPZkkVpNNApKGR4u7RDkJkxScfHaJuoePgA"
    private let apiKey: String = {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "OPENAI_API_KEY") as? String,
              !key.isEmpty else {
            assertionFailure("❌ OPENAI_API_KEY not found in Info.plist")
            return ""
        }
        return key
    }()
    
    enum FocusedField {
        case name, age, topic
    }
    
    var body: some View {
        NavigationView {
            GeometryReader { geometry in
                ZStack {
                    LinearGradient(
                        gradient: Gradient(colors: [
                            Color(red: 0.95, green: 0.97, blue: 1.0),
                            Color.white
                        ]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .ignoresSafeArea()
                    
                    ScrollView {
                        VStack(spacing: isLandscape ? 15 : 20) {
                            VStack(spacing: isLandscape ? 8 : 15) {
                                HStack {
                                    Spacer()
                                    Button(action: { showingLanguageSelector = true }) {
                                        HStack(spacing: 8) {
                                            Image(systemName: "book.fill")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                            Text(String(localized: "Story language"))
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                            Text(settingsManager.selectedLanguage.flag)
                                                .font(.title3)
                                            Text(settingsManager.selectedLanguage.name)
                                                .font(.subheadline)
                                                .fontWeight(.medium)
                                                .foregroundColor(.primary)
                                            Image(systemName: "chevron.down")
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                    }
                                    .glassCard(cornerRadius: 20)
                                }
                                .padding(.horizontal)
                                
                                Text(String(localized: "welcome_title"))
                                    .font(isLandscape ? .title2 : .largeTitle)
                                    .fontWeight(.bold)
                                    .foregroundColor(.primary)
                                
                                Text(String(localized: "welcome_subtitle"))
                                    .font(isLandscape ? .subheadline : .title3)
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal)
                            }
                            .padding(.top, isLandscape ? 10 : 20)
                            
                            VStack(spacing: isLandscape ? 12 : 16) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(String(localized: "child_name_label"))
                                        .font(isLandscape ? .body : .title3)
                                        .fontWeight(.semibold)
                                        .foregroundColor(.primary)
                                    TextField(String(localized: "EnterChildName"), text: $childName)
                                        .font(isLandscape ? .body : .title3)
                                        .padding()
                                        .glassCard()
                                        .focused($focusedField, equals: .name)
                                        .onSubmit { focusedField = .age }
                                        .submitLabel(.next)
                                }
                                
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(String(localized: "Age"))
                                        .font(isLandscape ? .body : .title3)
                                        .fontWeight(.semibold)
                                        .foregroundColor(.primary)
                                    TextField(String(localized: "EnterChildAge"), text: $childAge)
                                        .font(isLandscape ? .body : .title3)
                                        .padding()
                                        .glassCard()
                                        .keyboardType(.numberPad)
                                        .focused($focusedField, equals: .age)
                                        .onSubmit { focusedField = .topic }
                                        .onChange(of: childAge) { newValue in
                                            let filtered = newValue.filter { $0.isNumber }
                                            if filtered != newValue { childAge = filtered }
                                        }
                                }
                                
                               // .overlay {
                                //    if isGenerating && !networkMonitor.isConnected {
                                 //       NoInternetView {
                                            // onRetry — просто закрываем оверлей
                                   //         isGenerating = false
                                   //     }
                                   //     .transition(.opacity)
                                   // }
                             //   }
                                
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(String(localized: "Subject"))
                                        .font(isLandscape ? .body : .title3)
                                        .fontWeight(.semibold)
                                        .foregroundColor(.primary)
                                    TextField(String(localized: "SubjectHint"), text: $fairyTaleTopic)
                                        .font(isLandscape ? .body : .title3)
                                        .padding()
                                        .glassCard()
                                        .focused($focusedField, equals: .topic)
                                        .onSubmit {
                                            focusedField = nil
                                            if canGenerateFairyTale { generateFairyTale() }
                                        }
                                        .submitLabel(.done)
                                }
                                
                                Button(action: generateFairyTale) {
                                    HStack(spacing: 10) {
                                        if isGenerating {
                                            ProgressView()
                                                .progressViewStyle(CircularProgressViewStyle(tint: .blue))
                                                .scaleEffect(0.8)
                                        }
                                        Text(isGenerating ? String(localized: "Creation") : String(localized: "Create"))
                                            .font(.title3)
                                            .fontWeight(.semibold)
                                            .foregroundColor(canGenerateFairyTale && !isGenerating ? .blue : .gray)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, isLandscape ? 14 : 18)
                                }
                                .buttonStyle(GlassButtonStyle(isDisabled: !canGenerateFairyTale || isGenerating, color: .blue))
                                .disabled(!canGenerateFairyTale || isGenerating)
                                
                                if !networkMonitor.isConnected {
                                    HStack(spacing: 6) {
                                        Image(systemName: "wifi.slash")
                                            .font(.caption)
                                        Text(String(localized: "no_internet_banner"))
                                            .font(.caption)
                                    }
                                    .foregroundColor(.orange)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .glassCard(cornerRadius: 10)
                                    .transition(.move(edge: .top).combined(with: .opacity))
                                }
                            }
                            .padding(.horizontal, 20)
                            
                            if !generatedFairyTale.isEmpty {
                                VStack(alignment: .leading, spacing: 15) {
                                    Text(String(localized: "Story_label"))
                                        .font(isLandscape ? .headline : .title2)
                                        .fontWeight(.bold)
                                        .foregroundColor(.primary)
                                    
                                    ScrollView {
                                        Text(generatedFairyTale)
                                            .font(.body)
                                            .foregroundColor(.primary)
                                            .multilineTextAlignment(.leading)
                                            .lineSpacing(6)
                                            .padding()
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .frame(height: isLandscape ? 200 : 300)
                                    .glassCard()
                                    
                                    HStack(spacing: 15) {
                                        Button(action: saveFairyTale) {
                                            HStack {
                                                if isGeneratingCover {
                                                    ProgressView()
                                                        .progressViewStyle(CircularProgressViewStyle(tint: .green))
                                                        .scaleEffect(0.8)
                                                    Text(String(localized: "Creating cover...")).foregroundColor(.green)
                                                } else {
                                                    Image(systemName: "square.and.arrow.down").foregroundColor(.green)
                                                    Text(String(localized: "Save")).foregroundColor(.green)
                                                }
                                            }
                                            .font(.system(size: isLandscape ? 14 : 16, weight: .medium))
                                            .padding(.vertical, isLandscape ? 10 : 12)
                                            .frame(maxWidth: .infinity)
                                        }
                                        .buttonStyle(GlassButtonStyle(isDisabled: isGeneratingCover, color: .green))
                                        .disabled(isGeneratingCover)
                                        
                                        Button(action: readAloud) {
                                            HStack {
                                                Image(systemName: speechManager.isReading ? "stop.fill" : "speaker.wave.2.fill")
                                                    .foregroundColor(speechManager.isReading ? .red : .orange)
                                                Text(speechManager.isReading ? String(localized: "Stop") : String(localized: "ReadAloud"))
                                                    .foregroundColor(speechManager.isReading ? .red : .orange)
                                            }
                                            .font(.system(size: isLandscape ? 14 : 16, weight: .medium))
                                            .padding(.vertical, isLandscape ? 10 : 12)
                                            .frame(maxWidth: .infinity)
                                        }
                                        .buttonStyle(GlassButtonStyle(color: speechManager.isReading ? .red : .orange))
                                    }
                                }
                                .padding(.horizontal, 20)
                                .padding(.top, 10)
                            }
                            
                            Spacer(minLength: 20)
                        }
                    }
                    .onTapGesture { focusedField = nil }
                    if !networkMonitor.isConnected && isGenerating {
                                            NoInternetView {
                                                isGenerating = false
                                            }
                                            .transition(.opacity)
                                            .animation(.easeInOut, value: isGenerating)
                                            .zIndex(10)
                                        }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: {
                        focusedField = nil
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { showMenu.toggle() }
                    }) {
                        Image(systemName: "line.3.horizontal").font(.title2).foregroundColor(.primary)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: {
                        NotificationCenter.default.post(
                            name: NSNotification.Name("ShowPaywall"),
                            object: nil
                        )
                    }) {
                        Image(systemName: "crown.fill")
                            .font(.title2)
                            .foregroundColor(.yellow)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if focusedField != nil {
                    KeyboardToolbar(focusedField: focusedField) { newField in focusedField = newField }
                        .background(Color(.systemBackground))
                        .transition(.move(edge: .bottom))
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .sheet(isPresented: $showingLanguageSelector) {
            LanguageSelectorView(settingsManager: settingsManager, isPresented: $showingLanguageSelector, isLandscape: isLandscape)
        }
        .alert(String(localized: "Saving"), isPresented: $showingSaveAlert) {
            Button(String(localized: "ok_button")) { }
        } message: {
            Text(saveAlertMessage)
        }
        .onDisappear { speechManager.stopReading() }
    }
    
    private var canGenerateFairyTale: Bool {
        !childName.trimmingCharacters(in: .whitespaces).isEmpty &&
        !childAge.trimmingCharacters(in: .whitespaces).isEmpty &&
        !fairyTaleTopic.trimmingCharacters(in: .whitespaces).isEmpty
    }
    
    private func generateFairyTale() {
        
        guard canGenerateFairyTale else { return }
        
        guard networkMonitor.isConnected else {
            generatedFairyTale = String(localized: "no_internet_title")
            return
        }
        speechManager.stopReading()
        focusedField = nil
        isGenerating = true
        generatedFairyTale = ""
        
        Task {
            do {
                let fairyTale = try await generateFairyTaleWithAPI()
                await MainActor.run {
                    generatedFairyTale = fairyTale.isEmpty ? getLocalizedErrorMessage("empty_response") : fairyTale
                    isGenerating = false
                }
            } catch let apiError as APIError {
                await MainActor.run {
                    generatedFairyTale = apiError.errorDescription ?? getLocalizedErrorMessage("unknown_error")
                    isGenerating = false
                }
            } catch {
                await MainActor.run {
                    generatedFairyTale = getLocalizedErrorMessage("creation_error")
                    isGenerating = false
                }
            }
        }
    }
            
    private func getLocalizedErrorMessage(_ key: String) -> String {
        let languageCode = settingsManager.selectedLanguage.code
        let errorMessages: [String: [String: String]] = [
            "empty_response": [
                "en": "Empty response received. Please try again.",
                "ru": "Получен пустой ответ. Попробуйте еще раз.",
                "uk": "Отримано порожню відповідь. Спробуйте ще раз.",
                "ar": "تم استلام رد فارغ. يرجى المحاولة مرة أخرى."
            ],
            "unknown_error": [
                "en": "Unknown error occurred. Please try again.",
                "ru": "Произошла неизвестная ошибка. Попробуйте еще раз.",
                "uk": "Сталася невідома помилка. Спробуйте ще раз.",
                "ar": "حدث خطأ غير معروف. يرجى المحاولة مرة أخرى."
            ],
            "creation_error": [
                "en": "Error creating fairy tale. Please check your internet connection and try again.",
                "ru": "Ошибка создания сказки. Проверьте подключение к интернету и попробуйте еще раз.",
                "uk": "Помилка створення казки. Перевірте підключення до інтернету та спробуйте ще раз.",
                "ar": "خطأ في إنشاء الحكاية الخيالية. يرجى التحقق من اتصال الإنترنت والمحاولة مرة أخرى."
            ]
        ]
        return errorMessages[key]?[languageCode] ?? errorMessages[key]?["ru"] ?? "Произошла ошибка. Попробуйте еще раз."
    }
    
    private func generateFairyTaleWithAPI() async throws -> String {
        let name = childName.trimmingCharacters(in: .whitespaces)
        let age = childAge
        let topic = fairyTaleTopic.trimmingCharacters(in: .whitespaces)
        
        guard let template = promptsManager.getPromptTemplate(for: settingsManager.selectedLanguage.code) else {
            throw APIError.invalidTemplate
        }
        
        let prompt = promptsManager.createPromptString(template: template, childName: name, childAge: age, topic: topic)
        
        let url = URL(string: "https://api.openai.com/v1/chat/completions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let requestBody: [String: Any] = [
            "model": "gpt-3.5-turbo",
            "messages": [
                ["role": "system", "content": "You are a helpful assistant that creates children's fairy tales in any language requested."],
                ["role": "user", "content": prompt]
            ],
            "max_tokens": min(template.maxWords * 3, 1500),
            "temperature": template.temperature,
            "presence_penalty": 0.1,
            "frequency_penalty": 0.1
        ]
        
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        
        if httpResponse.statusCode != 200 {
            if let errorData = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let error = errorData["error"] as? [String: Any],
               let message = error["message"] as? String {
                throw APIError.apiError(message)
            }
            throw APIError.invalidResponse
        }
        
        let jsonResponse = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let choices = jsonResponse?["choices"] as? [[String: Any]],
              let firstChoice = choices.first,
              let message = firstChoice["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw APIError.invalidData
        }
        
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private func saveFairyTale() {
        guard !generatedFairyTale.isEmpty else { return }
        isGeneratingCover = true
        
        Task {
            var coverData: Data?
            do {
                let dateFormatter = DateFormatter()
                dateFormatter.dateStyle = .long
                dateFormatter.locale = Locale(identifier: "en_EN")
                
                let storyTitle = buildStoryTitle()
                let tempStory = Story(
                    title: storyTitle,
                    content: generatedFairyTale,
                    date: dateFormatter.string(from: Date()),
                    childName: childName,
                    childAge: childAge,
                    topic: fairyTaleTopic,
                    languageCode: settingsManager.selectedLanguage.code
                )
                coverData = try await imageGenerator.generateCoverImage(for: tempStory)
            } catch {
                print("Failed to generate cover: \(error.localizedDescription)")
            }
            
            await MainActor.run {
                let dateFormatter = DateFormatter()
                dateFormatter.dateStyle = .long
                dateFormatter.locale = Locale(identifier: "en_EN")
                
                let storyTitle = buildStoryTitle()
                let newStory = Story(
                    title: storyTitle,
                    content: generatedFairyTale,
                    date: dateFormatter.string(from: Date()),
                    childName: childName,
                    childAge: childAge,
                    topic: fairyTaleTopic,
                    languageCode: settingsManager.selectedLanguage.code,
                    coverImageData: coverData
                )
                
                storiesManager.saveStory(newStory)
                saveAlertMessage = "\(String(localized: "FairTale")) '\(storyTitle)' \(String(localized: "SavedIn"))"
                showingSaveAlert = true
                isGeneratingCover = false
            }
        }
    }
    
    private func buildStoryTitle() -> String {
        let name = childName.trimmingCharacters(in: .whitespaces)
        let topic = fairyTaleTopic.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty && !topic.isEmpty {
            return "\(name) \(String(localized: "and")) \(topic)"
        } else if !topic.isEmpty {
            return topic
        } else if !name.isEmpty {
            return String(format: String(localized: "story_for_name"), name)
        }
        return String(localized: "new_story")
    }
    
    private func readAloud() {
        if speechManager.isReading {
            speechManager.stopReading()
        } else {
            speechManager.startReading(text: generatedFairyTale, language: settingsManager.selectedLanguage.speechLanguage)
        }
    }
}

enum APIError: Error, LocalizedError {
    case invalidResponse
    case invalidData
    case invalidTemplate
    case apiError(String)
    
    var errorDescription: String? {
        switch self {
        case .invalidResponse: return getLocalizedError("network_error")
        case .invalidData: return getLocalizedError("data_error")
        case .invalidTemplate: return getLocalizedError("template_error")
        case .apiError(let message): return getLocalizedError("api_error") + ": \(message)"
        }
    }
    
    private func getLocalizedError(_ key: String) -> String {
        switch key {
        case "network_error": return NSLocalizedString("network_error", value: "Network error", comment: "Network error")
        case "data_error": return NSLocalizedString("data_error", value: "Data error", comment: "Data error")
        case "template_error": return NSLocalizedString("template_error", value: "Template error", comment: "Template error")
        case "api_error": return NSLocalizedString("api_error", value:  "API error", comment: "API error")
        default: return String(localized: "error_unknown")
        }
    }
}

// MARK: - Menu Options Enum
enum MenuOption: String, CaseIterable {
    case main = "main"
    case stories = "stories"
    case subscription = "subscription"
    case about = "about"
    
    var localizedTitle: String {
        switch self {
        case .main: return String(localized: "Home")
        case .stories: return String(localized: "Library")
        case .subscription: return String(localized: "subscription_title")
        case .about: return String(localized: "About")
        }
    }
    
    var iconName: String {
        switch self {
        case .main: return "house.fill"
        case .stories: return "book.fill"
        case .subscription: return "crown.fill"
        case .about: return "info.circle.fill"
        }
    }
}

// MARK: - Side Menu View
struct SideMenuView: View {
    @Binding var selectedView: MenuOption
    @Binding var showMenu: Bool
    let isLandscape: Bool
    
    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
            
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: isLandscape ? 8 : 12) {
                    Image("ImageMenu")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: isLandscape ? 45 : 60, height: isLandscape ? 45 : 60)
                        .clipShape(Circle())
                        .shadow(color: .black.opacity(0.2), radius: 5)
                    
                    Text(String(localized: "OnceUponAI"))
                        .font(isLandscape ? .title3 : .title2)
                        .fontWeight(.bold)
                        .foregroundColor(.primary)
                    
                    Text(String(localized: "Version 1.0.1"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.top, isLandscape ? 20 : 60)
                .padding(.horizontal, 20)
                .padding(.bottom, isLandscape ? 20 : 30)
                
                VStack(spacing: 8) {
                    ForEach(MenuOption.allCases, id: \.self) { option in
                        MenuItemView(option: option, isSelected: selectedView == option, isLandscape: isLandscape) {
                            selectedView = option
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { showMenu = false }
                        }
                    }
                }
                .padding(.horizontal, 12)
                
                Spacer()
                
                if isLandscape {
                    Text(String(localized: "swipe_to_navigate"))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 20)
                }
            }
        }
    }
}

// MARK: - Menu Item View
struct MenuItemView: View {
    let option: MenuOption
    let isSelected: Bool
    let isLandscape: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 15) {
                Image(systemName: option.iconName)
                    .font(.system(size: isLandscape ? 18 : 20))
                    .foregroundColor(isSelected ? .blue : .primary)
                    .frame(width: 25)
                
                Text(option.localizedTitle)
                    .font(.system(size: isLandscape ? 16 : 18, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(isSelected ? .blue : .primary)
                
                Spacer()
                
                if isSelected {
                    Circle().fill(Color.blue).frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, isLandscape ? 12 : 15)
        }
        .background(
            ZStack {
                if isSelected {
                    RoundedRectangle(cornerRadius: 12).fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: 12).fill(Color.blue.opacity(0.1))
                    RoundedRectangle(cornerRadius: 12).stroke(Color.blue.opacity(0.3), lineWidth: 1)
                }
            }
        )
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Stories View
struct StoriesView: View {
    @Binding var showMenu: Bool
    let isLandscape: Bool
    @ObservedObject var storiesManager: StoriesManager
    @State private var selectedStoryID: UUID?
    @State private var showingStoryDetail = false
    @State private var selectedLanguageFilter: String = "all"
    
    private var selectedStory: Story? {
        guard let id = selectedStoryID else { return nil }
        return storiesManager.stories.first { $0.id == id }
    }
    
    private var filteredStories: [Story] {
        selectedLanguageFilter == "all" ? storiesManager.stories : storiesManager.stories.filter { $0.languageCode == selectedLanguageFilter }
    }
    
    private var availableLanguages: [String] {
        Array(Set(storiesManager.stories.map { $0.languageCode })).sorted()
    }
    
    var body: some View {
        NavigationView {
            GeometryReader { geometry in
                ZStack {
                    LinearGradient(
                        gradient: Gradient(colors: [
                            Color(red: 0.95, green: 0.97, blue: 1.0),
                            Color.white
                        ]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .ignoresSafeArea()
                    
                    if filteredStories.isEmpty {
                        VStack(spacing: 20) {
                            Text(String(localized: "ThereAreNoSaved")).font(.title2).foregroundColor(.secondary)
                            Text(String(localized: "CreateNew")).font(.body).foregroundColor(.secondary).multilineTextAlignment(.center)
                        }
                    } else {
                        ScrollView {
                            VStack(spacing: 15) {
                                VStack(spacing: 10) {
                                    HStack {
                                        Text(String(localized: "Library"))
                                            .font(isLandscape ? .title2 : .largeTitle)
                                            .fontWeight(.bold)
                                            .foregroundColor(.primary)
                                        Spacer()
                                        Text("\(filteredStories.count) " + String(localized: "stories_in_collection"))
                                            .font(.subheadline)
                                            .foregroundColor(.secondary)
                                    }
                                    
                                    if availableLanguages.count > 1 {
                                        Picker("Language", selection: $selectedLanguageFilter) {
                                            Text(String(localized: "all_languages")).tag("all")
                                            ForEach(availableLanguages, id: \.self) { languageCode in
                                                if let language = Language.supportedLanguages.first(where: { $0.code == languageCode }) {
                                                    Text("\(language.flag) \(language.name)").tag(languageCode)
                                                }
                                            }
                                        }
                                        .pickerStyle(SegmentedPickerStyle())
                                    }
                                }
                                .padding(.horizontal, 20)
                                .padding(.top, 20)
                                .padding(.bottom, 10)
                                
                                if isLandscape {
                                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 15), GridItem(.flexible(), spacing: 15)], spacing: 15) {
                                        ForEach(filteredStories) { story in
                                            StoryCardView(story: story, isLandscape: isLandscape) {
                                                selectedStoryID = story.id
                                                showingStoryDetail = true
                                            }
                                            .contextMenu {
                                                Button(action: { storiesManager.deleteStory(story) }) {
                                                    Label(String(localized: "Delete"), systemImage: "trash")
                                                }
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 20)
                                } else {
                                    LazyVStack(spacing: 15) {
                                        ForEach(filteredStories) { story in
                                            StoryCardView(story: story, isLandscape: isLandscape) {
                                                selectedStoryID = story.id
                                                showingStoryDetail = true
                                            }
                                            .contextMenu {
                                                Button(action: { storiesManager.deleteStory(story) }) {
                                                    Label(String(localized: "Delete"), systemImage: "trash")
                                                }
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 20)
                                }
                            }
                            .padding(.bottom, 20)
                        }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { showMenu.toggle() }
                    }) {
                        Image(systemName: "line.3.horizontal").font(.title2).foregroundColor(.primary)
                    }
                }
            }
            .sheet(isPresented: $showingStoryDetail) {
                if let story = selectedStory {
                    StoryDetailView(story: story, isLandscape: isLandscape)
                } else {
                    Text(String(localized: "story_not_found")).padding()
                }
            }
            .onChange(of: showingStoryDetail) { newValue in
                if !newValue { selectedStoryID = nil }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

// MARK: - Story Card View
struct StoryCardView: View {
    let story: Story
    let isLandscape: Bool
    var onTap: (() -> Void)?
    
    private var displayTitle: String {
        if !story.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return story.title }
        else if !story.childName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !story.topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "\(story.childName) \(String(localized: "and")) \(story.topic)"
        } else if !story.topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return story.topic }
        return String(localized: "Untitled Story")
    }
    
    var body: some View {
        Button(action: { onTap?() }) {
            HStack(spacing: 12) {
                if let coverData = story.coverImageData, let uiImage = UIImage(data: coverData) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 80, height: 100)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .clipped()
                        .shadow(color: .black.opacity(0.1), radius: 5)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12).fill(.ultraThinMaterial)
                        RoundedRectangle(cornerRadius: 12).fill(Color.blue.opacity(0.2))
                        Image(systemName: "book.closed.fill").font(.system(size: 30)).foregroundColor(.blue)
                    }
                    .frame(width: 80, height: 100)
                }
                
                VStack(alignment: .leading, spacing: isLandscape ? 8 : 12) {
                    HStack {
                        Text(displayTitle)
                            .font(isLandscape ? .subheadline : .headline)
                            .fontWeight(.semibold)
                            .foregroundColor(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        if let language = Language.supportedLanguages.first(where: { $0.code == story.languageCode }) {
                            Text(language.flag).font(.caption)
                        }
                    }
                    
                    if !story.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(story.content)
                            .font(isLandscape ? .caption : .body)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(isLandscape ? 2 : 3)
                    } else {
                        Text(String(localized: "Empty story content"))
                            .font(isLandscape ? .caption : .body)
                            .foregroundColor(.secondary)
                            .italic()
                    }
                    
                    HStack {
                        if !story.topic.isEmpty {
                            Text("• \(story.topic)")
                                .font(.caption2)
                                .foregroundColor(.blue)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.blue.opacity(0.1)))
                        }
                        Spacer()
                        Text(story.date).font(.caption2).foregroundColor(.secondary)
                    }
                }
            }
            .padding(isLandscape ? 12 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .glassCard()
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Story Detail View
struct StoryDetailView: View {
    let story: Story
    let isLandscape: Bool
    @Environment(\.dismiss) private var dismiss
    @StateObject private var speechManager = SpeechManager()
    @State private var showingShareSheet = false
    
    var body: some View {
        NavigationView {
            GeometryReader { geometry in
                ZStack {
                    LinearGradient(
                        gradient: Gradient(colors: [
                            Color(red: 0.95, green: 0.97, blue: 1.0),
                            Color.white
                        ]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .ignoresSafeArea()
                    
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            if let coverData = story.coverImageData, let uiImage = UIImage(data: coverData) {
                                Image(uiImage: uiImage)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 250)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .clipped()
                                    .shadow(radius: 5)
                            }
                            
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text(story.title).font(.largeTitle).fontWeight(.bold).foregroundColor(.primary)
                                    Spacer()
                                    if let language = Language.supportedLanguages.first(where: { $0.code == story.languageCode }) {
                                        VStack {
                                            Text(language.flag).font(.title2)
                                            Text(language.name).font(.caption2).foregroundColor(.secondary)
                                        }
                                    }
                                }
                                
                                HStack {
                                    if !story.childName.isEmpty {
                                        Label(story.childName, systemImage: "person.fill").font(.subheadline).foregroundColor(.blue)
                                    }
                                    if !story.childAge.isEmpty {
                                        Label("\(story.childAge) \(String(localized: "years_old"))", systemImage: "birthday.cake").font(.subheadline).foregroundColor(.orange)
                                    }
                                    Spacer()
                                }
                                
                                if !story.topic.isEmpty {
                                    Text("\(String(localized: "topic_label")): \(story.topic)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .glassCard(cornerRadius: 8)
                                }
                                
                                Text(story.date).font(.caption).foregroundColor(.secondary)
                            }
                            
                            Group {
                                if story.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Text(String(localized: "no_content_available"))
                                        .font(.body).foregroundColor(.secondary).italic()
                                        .padding().frame(maxWidth: .infinity, alignment: .center)
                                        .glassCard()
                                } else {
                                    Text(story.content)
                                        .font(.body).foregroundColor(.primary).lineSpacing(8)
                                        .multilineTextAlignment(.leading)
                                        .padding().frame(maxWidth: .infinity, alignment: .leading)
                                        .glassCard()
                                }
                            }
                            
                            HStack(spacing: 15) {
                                Button(action: shareStory) {
                                    HStack {
                                        Image(systemName: "square.and.arrow.up").foregroundColor(.blue)
                                        Text(String(localized: "Share")).foregroundColor(.blue)
                                    }
                                    .font(.system(size: 16, weight: .medium))
                                    .padding(.vertical, 12)
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(GlassButtonStyle(color: .blue))
                                
                                Button(action: readAloud) {
                                    HStack {
                                        Image(systemName: speechManager.isReading ? "stop.fill" : "speaker.wave.2.fill")
                                            .foregroundColor(speechManager.isReading ? .red : .orange)
                                        Text(speechManager.isReading ? String(localized: "Stop") : String(localized: "ReadAloud"))
                                            .foregroundColor(speechManager.isReading ? .red : .orange)
                                    }
                                    .font(.system(size: 16, weight: .medium))
                                    .padding(.vertical, 12)
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(GlassButtonStyle(color: speechManager.isReading ? .red : .orange))
                                .disabled(story.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }
                        .padding(20)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(String(localized: "Close")) {
                        speechManager.stopReading()
                        dismiss()
                    }
                }
            }
        }
        .sheet(isPresented: $showingShareSheet) {
            ActivityViewController(activityItems: ["\(story.title)\n\n\(story.content)"], applicationActivities: nil)
        }
        .onDisappear { speechManager.stopReading() }
    }
    
    private func shareStory() { showingShareSheet = true }
    
    private func readAloud() {
        if speechManager.isReading {
            speechManager.stopReading()
        } else {
            let language = Language.supportedLanguages.first(where: { $0.code == story.languageCode })?.speechLanguage ?? "en-US"
            speechManager.startReading(text: story.content, language: language)
        }
    }
}

// MARK: - About View
struct AboutView: View {
    @Binding var showMenu: Bool
    let isLandscape: Bool
    @ObservedObject var subscriptionManager: SubscriptionStatusManager
    
    var subscriptionStatusText: String {
        if subscriptionManager.hasActiveSubscription {
            if let expiryDate = subscriptionManager.subscriptionExpiryDate {
                let formatter = DateFormatter()
                formatter.dateStyle = .long
                formatter.timeStyle = .none
                return String(format: String(localized: "active_until"), formatter.string(from: expiryDate))
            }
            return String(localized: "subscription_active")
        }
        return String(localized: "no_active_subscription")
    }
    
    var body: some View {
        NavigationView {
            GeometryReader { geometry in
                ZStack {
                    LinearGradient(
                        gradient: Gradient(colors: [
                            Color(red: 0.95, green: 0.97, blue: 1.0),
                            Color.white
                        ]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .ignoresSafeArea()
                    
                    if isLandscape {
                        HStack(spacing: 30) {
                            VStack(spacing: 15) {
                                Image(systemName: "info.circle.fill").font(.system(size: 60)).foregroundColor(.blue)
                                Text(String(localized: "About")).font(.title).fontWeight(.bold).foregroundColor(.primary).multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: geometry.size.width * 0.3)
                            
                            ScrollView {
                                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 15) {
                                    AboutSectionView(title: String(localized: "Version"), content: "1.0.1", icon: "number.circle.fill", isLandscape: isLandscape)
                                    AboutSectionView(title: String(localized: "subscription_title"), content: subscriptionStatusText, icon: subscriptionManager.hasActiveSubscription ? "checkmark.seal.fill" : "xmark.seal.fill", isLandscape: isLandscape)
                                    AboutSectionView(title: String(localized: "Developer"), content: "InfinityDev", icon: "person.circle.fill", isLandscape: isLandscape)
                                    AboutSectionView(title: String(localized: "Technologies"), content: "SwiftUI, iOS 15.0+, Xcode", icon: "hammer.circle.fill", isLandscape: isLandscape)
                                    AboutSectionView(title: String(localized: "Details"), content: String(localized: "features_list"), icon: "star.circle.fill", isLandscape: isLandscape)
                                }
                                .padding(.horizontal, 10)
                                
                                AboutSectionView(title: String(localized: "Description"), content: String(localized: "FullDescription"), icon: "doc.text.fill", isLandscape: isLandscape)
                                    .padding(.horizontal, 10)
                                    .padding(.top, 15)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 10)
                    } else {
                        ScrollView {
                            VStack(spacing: 30) {
                                VStack(spacing: 15) {
                                    Image(systemName: "info.circle.fill").font(.system(size: 80)).foregroundColor(.blue)
                                    Text(String(localized: "About")).font(.largeTitle).fontWeight(.bold).foregroundColor(.primary)
                                }
                                .padding(.top, 20)
                                
                                VStack(spacing: 20) {
                                    AboutSectionView(title: String(localized: "Version"), content: "1.0.1", icon: "number.circle.fill", isLandscape: isLandscape)
                                    AboutSectionView(title: String(localized: "subscription_title"), content: subscriptionStatusText, icon: subscriptionManager.hasActiveSubscription ? "checkmark.seal.fill" : "xmark.seal.fill", isLandscape: isLandscape)
                                    AboutSectionView(title: String(localized: "Developer"), content: "InfinityDev", icon: "person.circle.fill", isLandscape: isLandscape)
                                    AboutSectionView(title: String(localized: "Description"), content: String(localized: "FullDescription"), icon: "doc.text.fill", isLandscape: isLandscape)
                                    AboutSectionView(title: String(localized: "Details"), content: String(localized: "features_list"), icon: "star.circle.fill", isLandscape: isLandscape)
                                    AboutSectionView(title: String(localized: "Technologies"), content: "SwiftUI, iOS 15.0+, Xcode", icon: "hammer.circle.fill", isLandscape: isLandscape)
                                }
                                .padding(.horizontal)
                                
                                Spacer(minLength: 20)
                            }
                        }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { showMenu.toggle() }
                    }) {
                        Image(systemName: "line.3.horizontal").font(.title2).foregroundColor(.primary)
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .task { await subscriptionManager.checkSubscriptionStatus() }
    }
}

struct AboutSectionView: View {
    let title: String
    let content: String
    let icon: String
    let isLandscape: Bool
    
    var body: some View {
        HStack(alignment: .top, spacing: isLandscape ? 10 : 15) {
            Image(systemName: icon)
                .font(.system(size: isLandscape ? 20 : 24))
                .foregroundColor(.blue)
                .frame(width: isLandscape ? 25 : 30)
            
            VStack(alignment: .leading, spacing: isLandscape ? 4 : 8) {
                Text(title).font(isLandscape ? .subheadline : .headline).fontWeight(.semibold).foregroundColor(.primary)
                Text(content).font(isLandscape ? .caption : .body).foregroundColor(.secondary).multilineTextAlignment(.leading)
            }
            if !isLandscape { Spacer() }
        }
        .padding(isLandscape ? 12 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard()
    }
}


// ============================================================================
// MARK: - Subscription View (REWRITTEN: liquid glass, menu hamburger, cancel sub)
// ============================================================================

struct SubscriptionView: View {
    @ObservedObject var statusManager: SubscriptionStatusManager
    @Binding var showMenu: Bool          // ✅ menu binding вместо dismiss
    let isLandscape: Bool
    
    @State private var isProcessing = false
    @State private var errorMessage: String?
    @State private var showingError = false
    
    // Цвета для гградиентных акцентов карточек
    private let goldTop    = Color(red: 0.96, green: 0.88, blue: 0.55)
    private let goldBot    = Color(red: 0.90, green: 0.72, blue: 0.30)
    private let purpleTop  = Color(red: 0.68, green: 0.58, blue: 0.95)
    private let purpleBot  = Color(red: 0.50, green: 0.38, blue: 0.78)
    
    var body: some View {
        NavigationView {
            GeometryReader { geometry in
                ZStack {
                    // ─── background ───
                    LinearGradient(
                        gradient: Gradient(colors: [
                            Color(red: 0.95, green: 0.97, blue: 1.0),
                            Color.white
                        ]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .ignoresSafeArea()
                    
                    // ─── subtle floating blobs for depth ───
                    ZStack {
                        Ellipse()
                            .fill(Color(red: 0.88, green: 0.82, blue: 1.0).opacity(0.18))
                            .frame(width: 260, height: 260)
                            .offset(x: geometry.size.width * 0.35, y: -80)
                            .blur(radius: 40)
                        
                        Ellipse()
                            .fill(Color(red: 1.0, green: 0.90, blue: 0.60).opacity(0.15))
                            .frame(width: 200, height: 200)
                            .offset(x: -geometry.size.width * 0.25, y: geometry.size.height * 0.55)
                            .blur(radius: 35)
                    }
                    .ignoresSafeArea()
                    
                    // ─── content scroll ───
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: isLandscape ? 22 : 28) {
                            
                            // ── Header ──
                            headerSection
                            
                            // ── Active status banner (if subscribed) ──
                            if statusManager.hasActiveSubscription {
                                activeStatusBanner
                            }
                            
                            // ── Feature list ──
                            featureListSection
                            
                            // ── Product cards ──
                            productsSection
                            
                            // ── Restore & Cancel ──
                            bottomActionsSection
                            
                            // ── Legal footer ──
                            legalFooter
                            
                            Spacer(minLength: 30)
                        }
                        .padding(.horizontal, isLandscape ? 28 : 20)
                        .padding(.top, isLandscape ? 18 : 24)
                    }
                    
                    // ── Processing overlay ──
                    if isProcessing {
                        Color.black.opacity(0.35).ignoresSafeArea()
                        
                        VStack(spacing: 16) {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .scaleEffect(1.6)
                            Text(String(localized: "processing"))
                                .foregroundColor(.white)
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .padding(40)
                        .background(
                            ZStack {
                                RoundedRectangle(cornerRadius: 24)
                                    .fill(.ultraThinMaterial)
                                RoundedRectangle(cornerRadius: 24)
                                    .fill(Color.black.opacity(0.45))
                                RoundedRectangle(cornerRadius: 24)
                                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
                            }
                        )
                        .shadow(color: Color.black.opacity(0.25), radius: 20, x: 0, y: 8)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // ✅ Hamburger menu — как во всех остальных экранах
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                            showMenu.toggle()
                        }
                    }) {
                        Image(systemName: "line.3.horizontal")
                            .font(.title2)
                            .foregroundColor(.primary)
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .alert("Error", isPresented: $showingError) {
            Button(String(localized: "ok_button")) { }
        } message: {
            if let error = errorMessage { Text(error) }
        }
        .task {
            if statusManager.availableProducts.isEmpty {
                await statusManager.loadProducts()
            }
        }
    }
    
    // ─── HEADER ───────────────────────────────────────────────────────────
    private var headerSection: some View {
        VStack(spacing: isLandscape ? 8 : 12) {
            // Crown icon inside a glass circle
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 1.0, green: 0.92, blue: 0.50).opacity(0.25),
                                Color(red: 1.0, green: 0.80, blue: 0.30).opacity(0.12)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: isLandscape ? 72 : 84, height: isLandscape ? 72 : 84)
                    .overlay(
                        Circle().stroke(Color(red: 1.0, green: 0.85, blue: 0.45).opacity(0.45), lineWidth: 1.5)
                    )
                    .shadow(color: Color(red: 1.0, green: 0.82, blue: 0.35).opacity(0.30), radius: 14, x: 0, y: 4)
                
                Image(systemName: "crown.fill")
                    .font(.system(size: isLandscape ? 32 : 38))
                    .foregroundColor(Color(red: 0.95, green: 0.78, blue: 0.28))
            }
            
            Text(String(localized: "premium_subscription"))
                .font(isLandscape ? .title2 : .title)
                .fontWeight(.bold)
                .foregroundColor(.primary)
            
            Text(String(localized: "premium_subtitle"))
                .font(isLandscape ? .caption : .subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, isLandscape ? 40 : 20)
        }
    }
    
    // ─── ACTIVE STATUS BANNER ─────────────────────────────────────────────
    private var activeStatusBanner: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.15))
                    .frame(width: 36, height: 36)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundColor(.green)
            }
            
            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "active_subscription"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.primary)
                
                if let expiry = statusManager.subscriptionExpiryDate {
                    Text(String(format: String(localized: "renews_date"), expiry.formatted(date: .long, time: .omitted)))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 18)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 18)
                    .fill(Color.green.opacity(0.08))
                RoundedRectangle(cornerRadius: 18)
                    .stroke(Color.green.opacity(0.30), lineWidth: 1)
            }
        )
        .shadow(color: Color.green.opacity(0.10), radius: 8, x: 0, y: 3)
    }
    
    // ─── FEATURE LIST ─────────────────────────────────────────────────────
    private var featureListSection: some View {
        VStack(spacing: 0) {
            GlassFeatureRow(icon: "sparkles",     title:   String(localized: "feature_unlimited_title"),        subtitle: String(localized: "feature_unlimited_subtitle"),         iconColor: .blue)
            divider
            GlassFeatureRow(icon: "photo",           title: String(localized: "feature_cover_title"),          subtitle:  String(localized: "feature_cover_subtitle"),       iconColor: Color(red: 0.55, green: 0.78, blue: 0.98))
            divider
            GlassFeatureRow(icon: "speaker.wave.2",  title:  String(localized: "feature_tts_title"),          subtitle: String(localized: "feature_tts_subtitle"),                      iconColor: .orange)
            divider
            GlassFeatureRow(icon: "square.and.arrow.down", title: String(localized: "feature_save_title"),      subtitle: String(localized: "feature_save_subtitle"),         iconColor: .green)
        }
        .padding(.vertical, 6)
        .glassCard()
    }
    
    private var divider: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.12))
            .frame(height: 1)
            .padding(.horizontal, 16)
    }
    
    // ─── PRODUCTS ─────────────────────────────────────────────────────────
    private var productsSection: some View {
        Group {
            if statusManager.isLoadingProducts {
                ProgressView(String(localized: "loading_subscriptions"))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 30)
                    .frame(maxWidth: .infinity)
                    .glassCard()
                    
            } else if let error = statusManager.loadingError {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 32))
                        .foregroundColor(.orange)
                    Text(String(localized: "failed_load_subscriptions"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.primary)
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                    
                    Button(String(localized: "retry_button")) {
                        Task { await statusManager.loadProducts() }
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.blue)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 10)
                    .buttonStyle(GlassButtonStyle(color: .blue))
                }
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
                .glassCard()
                
            } else if statusManager.availableProducts.isEmpty {
                VStack(spacing: 10) {
                    Text(String(localized: "no_subscriptions_available"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.secondary)
                    Button(String(localized: "refresh_button")) {
                        Task { await statusManager.loadProducts() }
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.blue)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 10)
                    .buttonStyle(GlassButtonStyle(color: .blue))
                }
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
                .glassCard()
                
            } else {
                VStack(spacing: isLandscape ? 12 : 16) {
                    ForEach(statusManager.availableProducts, id: \.id) { product in
                        LiquidGlassProductCard(
                            product: product,
                            isActive: statusManager.activeProductID == product.id,
                            isProcessing: isProcessing
                        ) { purchaseProduct(product) }
                    }
                }
            }
        }
    }
    
    // ─── BOTTOM ACTIONS (Restore + Cancel) ────────────────────────────────
    private var bottomActionsSection: some View {
        VStack(spacing: isLandscape ? 10 : 14) {
            // Restore Purchases
            Button(action: restorePurchases) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 14))
                    Text(String(localized: "restore_purchases"))
                        .font(.system(size: 15, weight: .medium))
                }
                .foregroundColor(.blue)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }
            .buttonStyle(GlassButtonStyle(isDisabled: isProcessing, color: .blue))
            .disabled(isProcessing)
            
            // Cancel Subscription — только если есть активная подписка
            if statusManager.hasActiveSubscription {
                Button(action: openCancelSubscriptionSettings) {
                    HStack(spacing: 8) {
                        Image(systemName: "xmark.circle")
                            .font(.system(size: 14))
                        Text(String(localized: "cancel_subscription"))
                            .font(.system(size: 15, weight: .medium))
                    }
                    .foregroundColor(Color(red: 0.85, green: 0.25, blue: 0.25))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }
                .buttonStyle(GlassButtonStyle(color: Color(red: 0.85, green: 0.25, blue: 0.25)))
            }
        }
    }
    
    // ─── LEGAL FOOTER ─────────────────────────────────────────────────────
    private var legalFooter: some View {
        VStack(spacing: 6) {
            Text(String(localized: "auto_renewable_text"))
                .font(.caption2)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            
            HStack(spacing: 20) {
                Button(String(localized: "terms_of_service")) {
                    if let url = URL(string: "https://lagra2105.github.io/onceuponai-legal/terms-of-service.html") {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.caption2).foregroundColor(.blue)
                
                Button(String(localized: "privacy_policy")) {
                    if let url = URL(string: "https://lagra2105.github.io/onceuponai-legal/privacy-policy.html") {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.caption2).foregroundColor(.blue)
            }
        }
        .padding(.horizontal)
    }
    
    // ─── ACTIONS ──────────────────────────────────────────────────────────
    private func purchaseProduct(_ product: Product) {
        isProcessing = true
        errorMessage = nil
        Task {
            do {
                try await statusManager.purchase(product)
                await MainActor.run { isProcessing = false }
            } catch {
                await MainActor.run {
                    isProcessing = false
                    errorMessage = error.localizedDescription
                    showingError = true
                }
            }
        }
    }
    
    private func restorePurchases() {
        isProcessing = true
        errorMessage = nil
        Task {
            do {
                try await statusManager.restorePurchases()
                await MainActor.run {
                    isProcessing = false
                    if !statusManager.hasActiveSubscription {
                        errorMessage = String(localized: "no_active_subscriptions_found")
                        showingError = true
                    }
                }
            } catch {
                await MainActor.run {
                    isProcessing = false
                    errorMessage = error.localizedDescription
                    showingError = true
                }
            }
        }
    }
    
    /// Открывает страницу управления подписками в настройках iOS
    private func openCancelSubscriptionSettings() {
        if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
            UIApplication.shared.open(url)
        }
    }
}

// ============================================================================
// MARK: - Liquid-Glass Feature Row (для SubscriptionView)
// ============================================================================
struct GlassFeatureRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let iconColor: Color
    
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(iconColor.opacity(0.12))
                    .frame(width: 38, height: 38)
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundColor(iconColor)
            }
            
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.primary)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            Image(systemName: "checkmark")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.blue)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// ============================================================================
// MARK: - Liquid-Glass Product Card (заменяет SubscriptionProductCard)
// ============================================================================
struct LiquidGlassProductCard: View {
    let product: Product
    let isActive: Bool
    let isProcessing: Bool
    let onPurchase: () -> Void
    
    private var periodText: String {
        guard let sub = product.subscription else { return "" }
        switch sub.subscriptionPeriod.unit {
        case .month: return sub.subscriptionPeriod.value == 1 ? String(localized: "period_monthly") : String(format: String(localized: "period_months"), sub.subscriptionPeriod.value)
        case .year:  return String(localized: "period_yearly")
        default:     return ""
        }
    }
    
    private var isYearly: Bool {
        product.subscription?.subscriptionPeriod.unit == .year
    }
    
    private var badge: String? {
        guard let sub = product.subscription else { return nil }
        if sub.subscriptionPeriod.unit == .year { return String(localized: "badge_best_value") }
        if sub.subscriptionPeriod.value == 3   { return String(localized: "badge_popular") }
        return nil
    }
    
    // Accent colours per card variant
    private var accentTop: Color {
        if isYearly  { return Color(red: 0.96, green: 0.88, blue: 0.55) }
        if product.subscription?.subscriptionPeriod.value == 3 { return Color(red: 0.68, green: 0.58, blue: 0.95) }
        return Color(red: 0.56, green: 0.82, blue: 0.98)
    }
    private var accentBot: Color {
        if isYearly  { return Color(red: 0.90, green: 0.72, blue: 0.30) }
        if product.subscription?.subscriptionPeriod.value == 3 { return Color(red: 0.50, green: 0.38, blue: 0.78) }
        return Color(red: 0.28, green: 0.62, blue: 0.88)
    }
    
    var body: some View {
        Button(action: onPurchase) {
            VStack(spacing: 0) {
                // ── top stripe (accent gradient) ──
                Rectangle()
                    .fill(LinearGradient(colors: [accentTop, accentBot], startPoint: .leading, endPoint: .trailing))
                    .frame(height: 4)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 20))
                
                // ── card body ──
                HStack(alignment: .center, spacing: 0) {
                    // left: period + badge
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(periodText)
                                .font(.system(size: 17, weight: .bold))
                                .foregroundColor(.primary)
                            
                            if let badgeText = badge {
                                Text(badgeText)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        LinearGradient(colors: [accentTop, accentBot], startPoint: .leading, endPoint: .trailing)
                                    )
                                    .clipShape(Capsule())
                            }
                        }
                        
                        if isActive {
                            HStack(spacing: 5) {
                                Circle().fill(Color.green).frame(width: 7, height: 7)
                                Text(String(localized: "subscription_active_short"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.green)
                            }
                        }
                    }
                    
                    Spacer()
                    
                    // right: price
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(product.displayPrice)
                            .font(.system(size: 24, weight: .bold))
                            .foregroundColor(accentBot)
                        
                        if let sub = product.subscription {
                            Text("\((product.price as Decimal / Decimal(sub.subscriptionPeriod.unit == .year ? 12 : sub.subscriptionPeriod.value)).formatted(.currency(code: product.priceFormatStyle.currencyCode)))/mo")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
            }
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 20)
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: 20)
                        .fill(
                            isActive
                            ? Color.green.opacity(0.06)
                            : Color.white.opacity(0.18)
                        )
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(
                            isActive ? Color.green.opacity(0.35) : accentTop.opacity(0.30),
                            lineWidth: 1.2
                        )
                }
            )
            .shadow(color: isActive ? Color.green.opacity(0.12) : Color.black.opacity(0.08), radius: 10, x: 0, y: 4)
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(isActive || isProcessing)
        .opacity(isActive ? 0.75 : 1.0)
    }
}

// ============================================================================
// MARK: - SubscriptionProductCard (kept for PaywallView compatibility)
// ============================================================================
struct SubscriptionProductCard: View {
    let product: Product
    let isActive: Bool
    let isProcessing: Bool
    let onPurchase: () -> Void
    
    private var periodText: String {
        guard let subscription = product.subscription else { return "" }
        switch subscription.subscriptionPeriod.unit {
        case .month:
            let count = subscription.subscriptionPeriod.value
            return count == 1 ? String(localized: "period_monthly") : String(format: String(localized: "period_months"), count)
        case .year: return String(localized: "period_yearly")
        default: return ""
        }
    }
    
    private var savingsText: String? {
        guard let subscription = product.subscription else { return nil }
        if subscription.subscriptionPeriod.unit == .year { return String(localized: "savings_40") }
        else if subscription.subscriptionPeriod.value == 3 { return String(localized: "savings_20") }
        return nil
    }
    
    var body: some View {
        Button(action: onPurchase) {
            VStack(spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(periodText).font(.headline).foregroundColor(.primary)
                        if let savings = savingsText {
                            Text(savings).font(.caption).foregroundColor(.green).fontWeight(.semibold)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(product.displayPrice).font(.title2).fontWeight(.bold).foregroundColor(.blue)
                        if let subscription = product.subscription {
                            let pricePerMonth = (product.price as Decimal) / Decimal(subscription.subscriptionPeriod.value)
                            Text("\(pricePerMonth.formatted(.currency(code: product.priceFormatStyle.currencyCode)))/month")
                                .font(.caption2).foregroundColor(.secondary)
                        }
                    }
                }
                if isActive {
                    HStack {
                        Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                        Text(String(localized: "subscription_active_short")).font(.subheadline).foregroundColor(.green)
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .glassCard()
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(isActive ? Color.green : Color.blue.opacity(0.3), lineWidth: 2))
        .disabled(isActive || isProcessing)
        .opacity(isActive ? 0.7 : 1.0)
    }
}

// MARK: - Feature Row (generic, used in older code paths)
struct FeatureRow: View {
    let icon: String
    let text: String
    
    var body: some View {
        HStack(spacing: 15) {
            Image(systemName: icon).font(.system(size: 24)).foregroundColor(.blue).frame(width: 30)
            Text(text).font(.body).foregroundColor(.primary)
            Spacer()
        }
    }
}


// ============================================================================
// MARK: - SubscriptionStatusManager
// ============================================================================
import Foundation
import StoreKit

@MainActor
final class SubscriptionStatusManager: ObservableObject {
    @Published var hasActiveSubscription: Bool = false
    @Published var activeProductID: String?
    @Published var subscriptionExpiryDate: Date?
    @Published var isCheckingStatus = false
    @Published var availableProducts: [Product] = []
    @Published var loadingError: String?
    @Published var isLoadingProducts = false
    
    let subscriptionProductIDs: Set<String> = [
        "infinity_dev.onceuponai.subscription.monthly",
        "infinity_dev.onceuponai.subscription.quarterly",
        "infinity_dev.onceuponai.subscription.yearly"
    ]
    
    private var updateListenerTask: Task<Void, Error>?
    
    init() {
        updateListenerTask = observeTransactionUpdates()
    }
    
    deinit { updateListenerTask?.cancel() }
    
    // ── Load Products ──
    func loadProducts() async {
        guard !isLoadingProducts else { return }
        isLoadingProducts = true
        loadingError = nil
        defer { isLoadingProducts = false }
        
        do {
            let products = try await Product.products(for: Array(subscriptionProductIDs))
            
            if products.isEmpty {
                loadingError = String(localized: "error_load_products")
            }
            
            availableProducts = products.sorted { (product1, product2) in
                (product1.price as Decimal) < (product2.price as Decimal)
            }
        } catch {
            print("❌ Error loading products: \(error)")
            loadingError = String(format: String(localized: "error_loading"), error.localizedDescription)
            availableProducts = []
        }
    }
    
    // ── Transaction Updates Observer ──
    private func observeTransactionUpdates() -> Task<Void, Error> {
        Task.detached {
            for await result in StoreKit.Transaction.updates {
                await self.handleTransactionUpdate(result)
            }
        }
    }
    
    private func handleTransactionUpdate(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let transaction) = result else { return }
        if subscriptionProductIDs.contains(transaction.productID) {
            await transaction.finish()
            await checkSubscriptionStatus()
        }
    }
    
    // ── Check Subscription Status ──
    func checkSubscriptionStatus() async {
        // Если уже проверяем — ждём 0.5 сек и повторяем попытку один раз
        if isCheckingStatus {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !isCheckingStatus else { return }
        }
        isCheckingStatus = true
        defer { isCheckingStatus = false }

        var latestTransaction: StoreKit.Transaction?

        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            guard transaction.revocationDate == nil else { continue }

            if subscriptionProductIDs.contains(transaction.productID) {
                if let current = latestTransaction {
                    let currentExpiry = current.expirationDate ?? .distantPast
                    let newExpiry = transaction.expirationDate ?? .distantPast
                    if newExpiry > currentExpiry { latestTransaction = transaction }
                } else {
                    latestTransaction = transaction
                }
            }
        }

        if let transaction = latestTransaction,
           let expirationDate = transaction.expirationDate,
           expirationDate > Date() {
            hasActiveSubscription = true
            activeProductID = transaction.productID
            subscriptionExpiryDate = expirationDate
        } else {
            hasActiveSubscription = false
            activeProductID = nil
            subscriptionExpiryDate = nil
        }
    }
    
    // ── Purchase ──
    func purchase(_ product: Product) async throws {
        let result = try await product.purchase()
        switch result {
        case .success(let verification):
            guard case .verified(let transaction) = verification else {
                throw SubscriptionError.failedVerification
            }
            await transaction.finish()
            await checkSubscriptionStatus()
        case .userCancelled:
            throw SubscriptionError.userCancelled
        case .pending:
            throw SubscriptionError.purchasePending
        @unknown default:
            throw SubscriptionError.unknown
        }
    }
    
    // ── Restore ──
    func restorePurchases() async throws {
        do {
            try await AppStore.sync()
            await checkSubscriptionStatus()
        } catch {
            throw error
        }
    }
    
    // ── Helpers ──
    func getProductByID(_ productID: String) -> Product? {
        availableProducts.first { $0.id == productID }
    }
    
    #if DEBUG
    func debugReset() {
        hasActiveSubscription = false
        activeProductID = nil
        subscriptionExpiryDate = nil
    }
    #endif
}

// MARK: - Custom Errors
enum SubscriptionError: LocalizedError {
    case failedVerification
    case userCancelled
    case purchasePending
    case unknown
    case productsNotLoaded
    
    var errorDescription: String? {
        switch self {
        case .failedVerification: return String(localized: "error_verification")
        case .userCancelled:      return String(localized: "error_cancelled")
        case .purchasePending:    return String(localized: "error_pending")
        case .unknown:            return String(localized: "error_unknown")
        case .productsNotLoaded:  return String(localized: "error_products_not_loaded")
        }
    }
}




// MARK: - @main entry point
/*
@main
struct YourApp: App {
    var body: some Scene {
        WindowGroup {
            AppRootView()
        }
    }
}
*/
