# AGENTS.md — TChat

- Flutter uygulaması (Android + Windows), Türkçe arayüz, yeşil tema.
- Kod: `lib/main.dart` (uygulama/tema), `lib/api.dart` (API istemcisi),
  `lib/call.dart` (WebRTC sesli/görüntülü arama + arama ekranları),
  `lib/call_history.dart` (cihazda arama geçmişi),
  `lib/e2ee.dart` (uçtan uca şifreleme), `lib/screens/` (giriş, ana ekran, sohbet, ayarlar,
  hesap: kullanıcı adı değiştirme/hesap silme/QR ile cihaz bağlama).
- Ana ekran sekmeleri: Sohbetler, Aramalar (geçmiş + yeni arama), Arkadaşlar.
  Yeni sohbet/arama düğmesi (FAB), sohbet içinde kelime arama var.
- `android/` ve `windows/` klasörleri depoya commit edilmez; CI'da
  `flutter create` ile üretilir. Manifest izinleri workflow'da eklenir.
- API: `https://turbolu-api.vercel.app`, hesaplar
  turboluweb/TFORUM ile ortak (Turbolu hesabı). Sosyal giriş Cloudflare'da.
- Yeni mesaj/arama yoklaması polling ile yapılır (push yok): sohbette 2 sn,
  ana ekranda 5 sn, arama sinyali 1 sn; uygulama arka plandayken durur.
- Medya base64 ile gönderilir; ham dosya sınırı yaklaşık 4,5 MB.
- Token `flutter_secure_storage` içinde; "Beni hatırla" kapalıysa yalnızca
  bellekte tutulur.
- İmzalama otomatik: anahtarlar repoda şifreli (`signing/*.enc.b64`),
  parolalar GitHub secret'larında (ANDROID_KEYSTORE_PASS, WINDOWS_PFX_PASS).
