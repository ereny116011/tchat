# AGENTS.md — TChat

- Flutter uygulaması (Android + Windows), Türkçe arayüz, yeşil tema.
- Kod: `lib/main.dart` (uygulama/tema), `lib/api.dart` (Worker API),
  `lib/call.dart` (WebRTC sesli arama + arama ekranları),
  `lib/screens/` (giriş, ana ekran, sohbet).
- `android/` ve `windows/` klasörleri depoya commit edilmez; CI'da
  `flutter create` ile üretilir. Manifest izinleri workflow'da eklenir.
- API: `https://shrill-salad-a498.ereny116011.workers.dev`, hesaplar
  turboluweb/TFORUM ile ortak (Turbolu hesabı).
- Yeni mesaj/arama yoklaması 3 saniyelik polling ile yapılır (push yok).
- Medya base64 ile gönderilir; ham dosya sınırı yaklaşık 4,5 MB.
- Token `flutter_secure_storage` içinde; "Beni hatırla" kapalıysa yalnızca
  bellekte tutulur.
