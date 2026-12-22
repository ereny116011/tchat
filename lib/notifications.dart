/// Sistem bildirimi şimdilik kapalı.
///
/// flutter_local_notifications paketi 2.0.0 derlemesini iki platformda da
/// bozdu: Android'de core library desugaring'in uygulama Gradle'ında
/// açılmasını istiyor (CI platform klasörlerini her seferinde ürettiği için
/// bu ayar yoktu), Windows tarafı da atlbase.h / C++/WinRT istiyor.
/// Paket kaldırıldı; yeni mesaj uygulama açıkken ses ve sohbet listesiyle
/// fark edilir, kapalıyken push zaten yoktu (Firebase kullanılmıyor).
/// Geri eklemek için workflow'da desugaring yaması ve POST_NOTIFICATIONS
/// izni gerekir.
class Notifications {
  static Future<void> init() async {}

  static Future<void> show(String title, String body) async {}
}
