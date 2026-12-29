# TChat

Turbolu hesabıyla giriş yapılan mesajlaşma uygulaması. Android, iOS ve
Windows'ta çalışır (Flutter, tek kod tabanı). Arayüz dili Türkçe.

Hesaplar turboluweb ve TFORUM ile ortaktır; aynı kullanıcı adı ve parola
kullanılır. Google, Microsoft, Xbox ve GitHub ile de giriş yapılabilir.

## Özellikler

- Arkadaş ekleme, yazılı mesaj, fotoğraf, video ve sesli mesaj gönderme
- Grup sohbeti (üye ekleme/çıkarma, gruptan ayrılma)
- Mesaj cevaplama, emoji tepkisi, düzenleme, silme ve iletme
- Çevrimiçi durumu, son görülme ve "yazıyor..." göstergesi
- Profil fotoğrafı ve durum yazısı
- Kullanıcı adı değiştirme ve hesap silme (Ayarlar > Hesap)
- Web'de kullan: QR kod okutarak ya da kodu elle girerek web oturumu açma;
  QR ile bağlanınca şifre anahtarı web'e şifreli aktarılır, şifreli
  mesajlar web'de de açılır (parola girişiyle anahtar aktarılmaz)
- Sohbet sabitleme, arşivleme ve sessize alma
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
  yoklamayla bulunur (sohbette 2 sn, ana ekranda 5 sn; uygulama arka plandayken yoklama durur)

## İndirme

İmzalı sürümler GitHub Releases'te yayınlanır: Android için APK'lar
(arm64-v8a, armeabi-v7a, x86_64), Windows için `TChat-Setup.exe` ve zip,
iOS için imzasız `TChat.ipa`.

## iPhone'a kurulum (SideStore / AltStore)

iOS sürümü App Store'da değildir; ücretsiz Apple kimliğinle kendi
telefonuna kurarsın. Bilgisayarsız kurulum için SideStore önerilir:

1. iPhone'unda [SideStore](https://sidestore.io) kurulumunu yap
   (site, ilk kurulumda bilgisayardan bir kez eşleştirme ister;
   AltStore kullanıyorsan o da olur, adımlar aynı).
2. SideStore'da **Browse** sekmesine gir, üstteki **+** düğmesine dokun.
3. Kaynak adresi olarak şunu yapıştır ve ekle:

   ```
   https://raw.githubusercontent.com/ereny116011/tchat/main/apps.json
   ```

4. Listede **TChat** görünür; **FREE** düğmesine dokun, Apple kimliğinle
   giriş yapıp kurulumu onayla. Uygulama ana ekranına gelir.
5. Yeni sürüm çıktığında SideStore/AltStore güncellemeyi kendisi
   gösterir; tek dokunuşla güncellersin.

Bilmen gereken sınırlar:

- Ücretsiz Apple kimliğiyle kurulan uygulamalar **7 günde bir**
  yenilenmelidir; SideStore bunu arka planda kendisi yapar, ama
  telefonun ara sıra Wi-Fi'a bağlı ve SideStore'un çalışır durumda
  olması gerekir. Yenilenmezse uygulama açılmaz, silip yeniden
  kurman gerekmez; SideStore'dan yenilemen yeter.
- Ücretsiz kimlikle aynı anda en çok **3 uygulama** kurulabilir.
- **Push bildirimi yoktur**: uygulama kapalıyken yeni mesaj ve gelen
  arama gelmez; uygulama açıkken yoklamayla bulunur.
- Sesli/görüntülü aramada TURN sunucusu yoktur; bazı ağlarda arama
  bağlanamayabilir.

## Derleme

Platform klasörleri (`android/`, `ios/`, `windows/`) depoda tutulmaz;
GitHub Actions derleme sırasında `flutter create` ile üretir, imzalı
APK + imzasız iOS `.ipa` + Windows kurulum dosyasını Release olarak
yayınlar ve `apps.json` kaynağını yeni sürümle günceller
(`.github/workflows/build.yml`). İmzalama otomatiktir: anahtarlar repoda
şifreli durur (`signing/*.enc.b64`), parolalar GitHub secret'larındadır.

Yerelde derlemek için Flutter kurulu olmalı:

```bash
flutter create --platforms=android,ios,windows --project-name tchat --org app.turbolu /tmp/scaffold
cp -r /tmp/scaffold/android /tmp/scaffold/ios /tmp/scaffold/windows .
flutter pub get
flutter run            # bağlı cihazda
flutter build apk --release
flutter build windows --release   # yalnızca Windows'ta
flutter build ios --release --no-codesign   # yalnızca macOS'ta
```

Android'de mikrofon/kamera/internet izinleri manifest'e eklenmelidir
(workflow bunu otomatik yapar). Medya base64 ile gönderilir; ham dosya
sınırı yaklaşık 4,5 MB'dir.

## Lisans

GNU General Public License v3.0 (`LICENSE`).
