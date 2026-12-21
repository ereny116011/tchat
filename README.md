# TChat

Turbolu hesabıyla giriş yapılan mesajlaşma uygulaması. Android ve
Windows'ta çalışır (Flutter, tek kod tabanı). Arayüz dili Türkçe.

Hesaplar turboluweb ve TFORUM ile ortaktır; aynı kullanıcı adı ve parola
kullanılır. Google, Microsoft, Xbox ve GitHub ile de giriş yapılabilir.

## Özellikler

- Arkadaş ekleme, yazılı mesaj, fotoğraf, video ve sesli mesaj gönderme
- Grup sohbeti (üye ekleme/çıkarma, gruptan ayrılma)
- Mesaj cevaplama, emoji tepkisi, düzenleme, silme ve iletme
- Çevrimiçi durumu, son görülme ve "yazıyor..." göstergesi
- Profil fotoğrafı ve durum yazısı
- Sohbet sabitleme, arşivleme ve sessize alma
- Uygulama açıkken sistem bildirimi (kapalıyken push yok)
- Sesli ve görüntülü arama (WebRTC, cihazlar arasında)
- Aramalar sekmesi: arama geçmişi, cevapsız aramalar, tekrar arama
- Sohbet içinde kelime arama, sohbet listesinde arama
- WhatsApp tarzı tikler: tek tik gönderildi, çift tik teslim edildi,
  mavi çift tik okundu
- Uçtan uca şifreli birebir metin mesajları (grup mesajları şifreli değildir; X25519 + HKDF + AES-256-GCM;
  özel anahtar cihazda kalır, güvenlik kodu sohbette görülebilir)
- Ayarlar: bildirim sesi, arama zili ve mesaj gönderme sesi seçimi
- Renkli temalar, aydınlık/karanlık mod ve kendi temanı oluşturma
  (tema rengi ile mesaj baloncuklarının renkleri ayrı ayrı ayarlanır)
- "Beni hatırla" seçeneği

## Arka uç

- API: `https://turbolu-api.vercel.app` (Vercel, `/api/chat/*` uçları)
- Veri: Supabase PostgreSQL (Frankfurt)
- Fotoğraf/video: Wasmer volume
- Sosyal girişler Cloudflare Worker üzerinden yapılır; oturum köprüyle
  ana API'ye taşınır
- Arama sinyali sohbet API'sinden gider; ses ve görüntü cihazlar arasında
  akar (STUN var, TURN yok; bazı ağlarda arama bağlanamayabilir)
- Push bildirimi yoktur; yeni mesaj ve gelen arama uygulama açıkken
  yoklamayla bulunur (sohbette 2 sn, ana ekranda 5 sn)

## İndirme

İmzalı sürümler GitHub Releases'te yayınlanır: Android için APK'lar
(arm64-v8a, armeabi-v7a, x86_64), Windows için `TChat-Setup.exe` ve zip.

## Derleme

Platform klasörleri (`android/`, `windows/`) depoda tutulmaz; GitHub
Actions derleme sırasında `flutter create` ile üretir, imzalı APK +
Windows kurulum dosyasını Release olarak yayınlar
(`.github/workflows/build.yml`). İmzalama otomatiktir: anahtarlar repoda
şifreli durur (`signing/*.enc.b64`), parolalar GitHub secret'larındadır.

Yerelde derlemek için Flutter kurulu olmalı:

```bash
flutter create --platforms=android,windows --project-name tchat --org app.turbolu /tmp/scaffold
cp -r /tmp/scaffold/android /tmp/scaffold/windows .
flutter pub get
flutter run            # bağlı cihazda
flutter build apk --release
flutter build windows --release   # yalnızca Windows'ta
```

Android'de mikrofon/kamera/internet izinleri manifest'e eklenmelidir
(workflow bunu otomatik yapar). Medya base64 ile gönderilir; ham dosya
sınırı yaklaşık 4,5 MB'dir.

## Lisans

GNU General Public License v3.0 (`LICENSE`).
