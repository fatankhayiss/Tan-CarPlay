/// Template konfigurasi rahasia lokal (AMAN di-upload ke GitHub).
///
/// Cara pakai setelah clone dari GitHub:
/// 1. Duplikat file ini menjadi `lib/config/secrets.local.dart`
/// 2. Isi `agnesApiKey` dengan API Key Agnes AI milik kamu.
/// File `secrets.local.dart` sudah di-ignore di `.gitignore` sehingga tidak akan
/// pernah ter-upload ke GitHub.
class LocalSecrets {
  static const String agnesBaseUrl = 'https://apihub.agnes-ai.com/v1';

  /// Tempel API Key Agnes AI kamu di sini (di dalam file `secrets.local.dart`).
  static const String agnesApiKey = '';

  /// Pilihan model resmi: 'agnes-3.0-flash' atau 'agnes-2.5-flash'
  static const String defaultAgnesModel = 'agnes-3.0-flash';

  /// Tempel Google Maps Platform API Key kamu di sini (Maps SDK for Android,
  /// Places API (New), & Routes API). Otomatis terbaca oleh Android Gradle
  /// maupun Dart tanpa perlu input dua kali!
  static const String googleMapsApiKey = '';
}
