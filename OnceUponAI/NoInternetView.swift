import SwiftUI

struct NoInternetView: View {
    let onRetry: () -> Void
    @State private var isAnimating = false
    @State private var isRetrying = false
    
    var body: some View {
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
            
            VStack(spacing: 30) {
                Spacer()
                
                // Анимированная иконка
                ZStack {
                    Circle()
                        .fill(Color.orange.opacity(0.1))
                        .frame(width: 140, height: 140)
                        .scaleEffect(isAnimating ? 1.1 : 1.0)
                    
                    Circle()
                        .fill(Color.orange.opacity(0.15))
                        .frame(width: 110, height: 110)
                    
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 52))
                        .foregroundColor(.orange)
                        .symbolEffect(.bounce, value: isAnimating)
                }
                .animation(
                    .easeInOut(duration: 2.0).repeatForever(autoreverses: true),
                    value: isAnimating
                )
                
                // Текст
                VStack(spacing: 12) {
                    Text(String(localized: "no_internet_title"))
                        .font(.title)
                        .fontWeight(.bold)
                        .foregroundColor(.primary)
                        .multilineTextAlignment(.center)
                    
                    Text(String(localized: "no_internet_subtitle"))
                        .font(.body)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                        .lineSpacing(4)
                }
                
                // Подсказки
                VStack(spacing: 12) {
                    NoInternetHintRow(
                        icon: "wifi",
                        text: String(localized: "no_internet_hint_wifi")
                    )
                    NoInternetHintRow(
                        icon: "antenna.radiowaves.left.and.right",
                        text: String(localized: "no_internet_hint_cellular")
                    )
                    NoInternetHintRow(
                        icon: "airplane.slash",
                        text: String(localized: "no_internet_hint_airplane")
                    )
                }
                .padding(.horizontal, 40)
                
                Spacer()
                
                // Кнопка Retry
                Button(action: {
                    isRetrying = true
                    // Небольшая задержка для визуального фидбека
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        isRetrying = false
                        onRetry()
                    }
                }) {
                    HStack(spacing: 10) {
                        if isRetrying {
                            ProgressView()
                                .progressViewStyle(
                                    CircularProgressViewStyle(tint: .orange)
                                )
                                .scaleEffect(0.9)
                            Text(String(localized: "no_internet_checking"))
                                .font(.headline)
                                .foregroundColor(.orange)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.headline)
                                .foregroundColor(.orange)
                            Text(String(localized: "no_internet_retry"))
                                .font(.headline)
                                .foregroundColor(.orange)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                }
                .buttonStyle(GlassButtonStyle(color: .orange))
                .padding(.horizontal, 40)
                .disabled(isRetrying)
                
                Text(String(localized: "no_internet_footer"))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                    .padding(.bottom, 40)
            }
        }
        .onAppear {
            isAnimating = true
        }
    }
}

// MARK: - Hint Row
struct NoInternetHintRow: View {
    let icon: String
    let text: String
    
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundColor(.orange)
                .frame(width: 24)
            
            Text(text)
                .font(.subheadline)
                .foregroundColor(.secondary)
            
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassCard(cornerRadius: 12)
    }
}
