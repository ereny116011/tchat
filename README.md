# TChat

Turbolu hesabıyla giriş yapılan mesajlaşma uygulaması: arkadaş ekleme,
yazılı mesaj, fotoğraf/video gönderme ve sesli arama. Android ve Windows'ta
çalışır (Flutter).

- Hesaplar turboluweb/TFORUM ile ortaktır; aynı kullanıcı adı ve parola.
- Arka uç: turboluweb Cloudflare Worker API'si (`/api/chat/*` uçları).
- Sesli arama WebRTC ile cihazlar arasında akar; sinyal sohbet API'sinden gider.
- Arayüz dili Türkçe, koyu/aydınlık tema.

## Derleme

Platform klasörleri (`android/`, `windows/`) depoda tutulmaz; GitHub Actions
derleme sırasında `flutter create` ile üretir ve APK + Windows zip çıktısını
artifact olarak yükler (`.github/workflows/build.yml`).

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
(workflow bunu otomatik yapar).

## Lisans

GNU General Public License v3.0 (`LICENSE`).
