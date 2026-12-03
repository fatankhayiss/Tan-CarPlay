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

  /// Pilihan model resmi Agnes AI: 'agnes-3.0-flash' atau 'agnes-2.5-flash'
  static const String defaultAgnesModel = 'agnes-3.0-flash';
}
