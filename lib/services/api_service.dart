import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Konfigurasi URL Backend REST API (Flask + MySQL via Ngrok).
/// Default diarahkan ke domain ngrok aktif, dan dapat diganti saat build/run via:
/// `flutter run --dart-define=API_BASE_URL=https://<domain-ngrok>/api`
class ApiConfig {
  ApiConfig._();

  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://snowman-stout-knickers.ngrok-free.dev/api',
  );

  static String get cleanBaseUrl =>
      baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
}

class ApiException implements Exception {
  final int statusCode;
  final String message;
  final Map<String, String> errors;

  ApiException({
    required this.statusCode,
    required this.message,
    this.errors = const {},
  });

  @override
  String toString() => message;
}

class NotificationsPageResult {
  final List<Map<String, dynamic>> items;
  final int unreadCount;

  const NotificationsPageResult({
    required this.items,
    required this.unreadCount,
  });
}

class ApiService {
  ApiService._();

  static const Duration _timeout = Duration(seconds: 20);

  static Future<Map<String, String>> _authHeaders() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw ApiException(
        statusCode: 401,
        message: 'Sesi Firebase belum login. Silakan login terlebih dahulu.',
      );
    }

    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw ApiException(
        statusCode: 401,
        message: 'Gagal mengambil Firebase ID Token.',
      );
    }

    return {
      'Authorization': 'Bearer $idToken',
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      // Lewati halaman peringatan browser dari Ngrok Free Plan
      'ngrok-skip-browser-warning': 'true',
    };
  }

  static Uri _uri(String path, [Map<String, String>? query]) {
    final normalized = path.startsWith('/') ? path : '/$path';
    return Uri.parse('${ApiConfig.cleanBaseUrl}$normalized')
        .replace(queryParameters: query);
  }

  static Map<String, dynamic> _parseResponse(http.Response response) {
    Map<String, dynamic> decoded;
    try {
      final raw = jsonDecode(response.body);
      if (raw is Map<String, dynamic>) {
        decoded = raw;
      } else {
        throw const FormatException('Response bukan JSON object');
      }
    } catch (_) {
      final snippet = response.body.length > 120
          ? '${response.body.substring(0, 120)}...'
          : response.body;
      throw ApiException(
        statusCode: response.statusCode,
        message:
            'Server mengembalikan respons non-JSON (HTTP ${response.statusCode}). '
            'Pastikan Flask port 5000 dan Ngrok sedang aktif.\n$snippet',
      );
    }

    final success = decoded['success'] == true;
    if (response.statusCode >= 200 && response.statusCode < 300 && success) {
      return decoded;
    }

    final rawErrors = decoded['errors'];
    final fieldErrors = <String, String>{};
    if (rawErrors is Map) {
      for (final entry in rawErrors.entries) {
        fieldErrors[entry.key.toString()] = entry.value.toString();
      }
    }

    throw ApiException(
      statusCode: response.statusCode,
      message: decoded['message']?.toString() ??
          'Permintaan gagal (HTTP ${response.statusCode})',
      errors: fieldErrors,
    );
  }

  static Future<Map<String, dynamic>> _send(
    Future<http.Response> Function() requestFn,
  ) async {
    try {
      final response = await requestFn().timeout(_timeout);
      return _parseResponse(response);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw ApiException(
        statusCode: 408,
        message: 'Koneksi ke server timeout. Periksa koneksi internet & Ngrok.',
      );
    } on SocketException {
      throw ApiException(
        statusCode: 0,
        message: 'Tidak dapat terhubung ke server API. Pastikan Ngrok & Flask aktif.',
      );
    } catch (e) {
      throw ApiException(statusCode: 0, message: 'Gagal menghubungi server: $e');
    }
  }

  /// POST /api/me/login — sinkronisasi / daftarkan user Firebase ke MySQL.
  static Future<Map<String, dynamic>> syncLogin() async {
    final headers = await _authHeaders();
    final res = await _send(
      () => http.post(_uri('/me/login'), headers: headers),
    );
    return Map<String, dynamic>.from(res['data'] as Map);
  }

  /// GET /api/me — ambil profil user yang sedang login.
  static Future<Map<String, dynamic>> getProfile() async {
    final headers = await _authHeaders();
    final res = await _send(() => http.get(_uri('/me'), headers: headers));
    return Map<String, dynamic>.from(res['data'] as Map);
  }

  /// PUT /api/me — perbarui profil user di MySQL.
  static Future<Map<String, dynamic>> updateProfile({
    String? name,
    String? nim,
    String? prodi,
    int? angkatan,
    String? phone,
    String? alamat,
  }) async {
    final headers = await _authHeaders();
    final payload = <String, dynamic>{
      'name': name,
      'nim': nim,
      'prodi': prodi,
      'angkatan': angkatan,
      'phone': phone,
      'alamat': alamat,
    };

    final res = await _send(
      () => http.put(
        _uri('/me'),
        headers: headers,
        body: jsonEncode(payload),
      ),
    );
    return Map<String, dynamic>.from(res['data'] as Map);
  }

  /// POST /api/me/devices — daftarkan / update FCM token perangkat ke MySQL.
  static Future<void> registerDevice(
    String fcmToken, {
    String? deviceName,
  }) async {
    final token = fcmToken.trim();
    if (token.isEmpty) return;

    final headers = await _authHeaders();
    final platform = kIsWeb
        ? 'web'
        : Platform.isIOS
            ? 'ios'
            : 'android';

    final resolvedName = deviceName ??
        (kIsWeb
            ? 'Web Browser'
            : '${platform.toUpperCase()} (${Platform.operatingSystemVersion.split(' ').first})');

    await _send(
      () => http.post(
        _uri('/me/devices'),
        headers: headers,
        body: jsonEncode({
          'fcm_token': token,
          'platform': platform,
          'device_name': resolvedName,
        }),
      ),
    );
  }

  /// `DELETE /api/me/devices/<fcm_token>` — hapus token HP saat logout.
  static Future<void> unregisterDevice(String fcmToken) async {
    final token = fcmToken.trim();
    if (token.isEmpty) return;

    final headers = await _authHeaders();
    final encoded = Uri.encodeComponent(token);
    await _send(
      () => http.delete(_uri('/me/devices/$encoded'), headers: headers),
    );
  }

  /// GET /api/me/notifications — ambil kotak masuk notifikasi & jumlah belum dibaca.
  static Future<NotificationsPageResult> getNotifications({
    bool unreadOnly = false,
    int limit = 30,
    int offset = 0,
  }) async {
    final headers = await _authHeaders();
    final query = <String, String>{
      'limit': limit.toString(),
      'offset': offset.toString(),
      if (unreadOnly) 'unread': '1',
    };

    final res = await _send(
      () => http.get(_uri('/me/notifications', query), headers: headers),
    );

    final rawList = (res['data'] as List?) ?? const [];
    final items = rawList
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final unreadCount = (res['unread_count'] as num?)?.toInt() ?? 0;

    return NotificationsPageResult(items: items, unreadCount: unreadCount);
  }

  /// `PATCH /api/me/notifications/<id>/read` — tandai satu notifikasi sudah dibaca.
  static Future<void> markNotificationRead(int notificationId) async {
    final headers = await _authHeaders();
    await _send(
      () => http.patch(
        _uri('/me/notifications/$notificationId/read'),
        headers: headers,
      ),
    );
  }

  /// PATCH /api/me/notifications/read-all — tandai semua notifikasi sudah dibaca.
  static Future<int> markAllNotificationsRead() async {
    final headers = await _authHeaders();
    final res = await _send(
      () => http.patch(_uri('/me/notifications/read-all'), headers: headers),
    );
    final data = res['data'];
    if (data is Map && data['updated'] is num) {
      return (data['updated'] as num).toInt();
    }
    return 0;
  }
}
