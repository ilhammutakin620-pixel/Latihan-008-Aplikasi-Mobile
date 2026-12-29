import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:login_firebase/models/app_notification.dart';
import 'package:login_firebase/models/chat.dart';
import 'package:login_firebase/models/run.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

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

  /// Origin server tanpa suffix `/api` (dipakai untuk URL upload dan WebSocket).
  static String get origin {
    final clean = cleanBaseUrl;
    if (clean.endsWith('/api')) {
      return clean.substring(0, clean.length - 4);
    }
    return clean;
  }

  /// Ubah path relatif (`/uploads/chat/...`) menjadi URL penuh server aktif.
  static String resolveUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final normalized = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    return '$origin$normalized';
  }

  /// Bangun URI WebSocket (`ws://` atau `wss://`) untuk `/ws/chats/{chatId}`.
  static Uri chatWebSocketUri(int chatId, String idToken) {
    final httpUri = Uri.parse(origin);
    final wsScheme = httpUri.scheme == 'https' ? 'wss' : 'ws';
    return httpUri.replace(
      scheme: wsScheme,
      path: '/ws/chats/$chatId',
      queryParameters: {'token': idToken},
    );
  }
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

  List<AppNotification> get notifications =>
      items.map(AppNotification.fromJson).toList();
}

class ApiService {
  ApiService._();

  static const Duration _timeout = Duration(seconds: 20);

  static Future<String> getFirebaseIdToken() async {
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
    return idToken;
  }

  static Future<Map<String, String>> _authHeaders() async {
    final idToken = await getFirebaseIdToken();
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

  // =========================================================================
  // BAGIAN 3 — [Materi 10] Chat
  // =========================================================================

  /// GET /api/me/contacts?search= — user yang bisa diajak chat.
  static Future<List<ChatUser>> getContacts({String search = ''}) async {
    final headers = await _authHeaders();
    final query = search.isEmpty ? null : {'search': search};
    final res = await _send(
      () => http.get(_uri('/me/contacts', query), headers: headers),
    );
    return (res['data'] as List)
        .map((item) => ChatUser.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList();
  }

  /// GET /api/me/chats — daftar percakapan + total belum dibaca.
  static Future<ChatList> getChats() async {
    final headers = await _authHeaders();
    final res = await _send(
      () => http.get(_uri('/me/chats'), headers: headers),
    );
    final items = (res['data'] as List)
        .map((item) =>
            Conversation.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList();
    return ChatList(
      items: items,
      totalUnread: (res['total_unread'] as num?)?.toInt() ?? 0,
    );
  }

  /// POST /api/me/chats — buka chat dengan user lain (dibuat jika belum ada).
  static Future<Conversation> openChat(int userId) async {
    final headers = await _authHeaders();
    final res = await _send(
      () => http.post(
        _uri('/me/chats'),
        headers: headers,
        body: jsonEncode({'user_id': userId}),
      ),
    );
    return Conversation.fromJson(Map<String, dynamic>.from(res['data'] as Map));
  }

  /// GET /api/me/chats/{id}/messages
  ///   afterId  → hanya pesan BARU setelah id ini (polling)
  ///   beforeId → pesan LAMA sebelum id ini (scroll ke atas)
  static Future<MessagePage> getMessages(
    int chatId, {
    int? afterId,
    int? beforeId,
  }) async {
    final headers = await _authHeaders();
    final query = <String, String>{
      if (afterId != null) 'after_id': '$afterId',
      if (beforeId != null) 'before_id': '$beforeId',
    };
    final res = await _send(
      () => http.get(
        _uri('/me/chats/$chatId/messages', query.isEmpty ? null : query),
        headers: headers,
      ),
    );
    return MessagePage(
      messages: (res['data'] as List)
          .map((item) =>
              ChatMessage.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList(),
      deliveredUpTo: (res['delivered_up_to'] as num?)?.toInt() ?? 0,
      readUpTo: (res['read_up_to'] as num?)?.toInt() ?? 0,
      hasMore: res['has_more'] as bool? ?? false,
      peer: res['peer'] == null
          ? null
          : ChatUser.fromJson(Map<String, dynamic>.from(res['peer'] as Map)),
      chatType: res['chat_type']?.toString() ?? 'private',
      chatTitle: res['chat_title']?.toString(),
      members: (res['members'] as List?)
              ?.map((item) =>
                  ChatUser.fromJson(Map<String, dynamic>.from(item as Map)))
              .toList() ??
          const [],
      deletedIds: (res['deleted_ids'] as List?)
              ?.map((e) => (e as num).toInt())
              .toList() ??
          const [],
      peerTyping: res['peer_typing'] as bool? ?? false,
    );
  }

  /// POST /api/me/chats/{id}/messages — kirim pesan.
  /// clientId yang sama boleh dikirim ulang: server tidak akan membuat pesan dobel.
  static Future<ChatMessage> sendMessage(
    int chatId,
    String body,
    String clientId,
  ) async {
    final headers = await _authHeaders();
    final res = await _send(
      () => http.post(
        _uri('/me/chats/$chatId/messages'),
        headers: headers,
        body: jsonEncode({'body': body, 'client_id': clientId}),
      ),
    );
    return ChatMessage.fromJson(Map<String, dynamic>.from(res['data'] as Map));
  }

  /// PATCH /api/me/chats/{id}/read - semua pesan di chat ini sudah dibaca.
  static Future<void> markChatRead(int chatId) async {
    final headers = await _authHeaders();
    await _send(
      () => http.patch(_uri('/me/chats/$chatId/read'), headers: headers),
    );
  }

  /// DELETE /api/me/chats/{id}/messages/{messageId} - hapus pesan milik sendiri (<= 1 jam).
  static Future<ChatMessage> deleteMessage(int chatId, int messageId) async {
    final headers = await _authHeaders();
    final res = await _send(
      () => http.delete(
        _uri('/me/chats/$chatId/messages/$messageId'),
        headers: headers,
      ),
    );
    return ChatMessage.fromJson(Map<String, dynamic>.from(res['data'] as Map));
  }

  /// POST /api/me/chats/{id}/typing - kirim indikator sedang mengetik (push data-only).
  static Future<void> sendTyping(int chatId) async {
    final headers = await _authHeaders();
    await _send(
      () => http.post(_uri('/me/chats/$chatId/typing'), headers: headers),
    );
  }

  /// POST /api/me/groups - buat grup chat baru (Latihan D).
  static Future<Conversation> createGroup({
    required String title,
    required List<int> userIds,
  }) async {
    final headers = await _authHeaders();
    final res = await _send(
      () => http.post(
        _uri('/me/groups'),
        headers: headers,
        body: jsonEncode({'title': title, 'user_ids': userIds}),
      ),
    );
    return Conversation.fromJson(Map<String, dynamic>.from(res['data'] as Map));
  }

  /// POST /api/me/chats/{id}/images - upload & kirim gambar via multipart/form-data (Latihan E).
  static Future<ChatMessage> sendImageMessage(
    int chatId,
    String filePath, {
    String caption = '',
    String? clientId,
  }) async {
    final idToken = await getFirebaseIdToken();
    try {
      final req = http.MultipartRequest(
        'POST',
        _uri('/me/chats/$chatId/images'),
      );
      req.headers.addAll({
        'Authorization': 'Bearer $idToken',
        'Accept': 'application/json',
        'ngrok-skip-browser-warning': 'true',
      });
      if (caption.trim().isNotEmpty) {
        req.fields['body'] = caption.trim();
      }
      if (clientId != null && clientId.isNotEmpty) {
        req.fields['client_id'] = clientId;
      }
      req.files.add(await http.MultipartFile.fromPath('image', filePath));

      final streamed = await req.send().timeout(_timeout);
      final response = await http.Response.fromStream(streamed);
      final res = _parseResponse(response);
      return ChatMessage.fromJson(
        Map<String, dynamic>.from(res['data'] as Map),
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw ApiException(
        statusCode: 408,
        message: 'Upload gambar timeout. Periksa koneksi internet & Ngrok.',
      );
    } on SocketException {
      throw ApiException(
        statusCode: 0,
        message: 'Tidak dapat terhubung ke server API saat mengunggah gambar.',
      );
    } catch (e) {
      throw ApiException(
        statusCode: 0,
        message: 'Gagal mengunggah gambar: $e',
      );
    }
  }

  /// Hubungkan WebSocket ke `/ws/chats/{chatId}` (Latihan F).
  static Future<WebSocketChannel> connectChatSocket(int chatId) async {
    final idToken = await getFirebaseIdToken();
    final uri = ApiConfig.chatWebSocketUri(chatId, idToken);
    if (kIsWeb) {
      return WebSocketChannel.connect(uri);
    }
    return IOWebSocketChannel.connect(
      uri,
      headers: {
        'Authorization': 'Bearer $idToken',
        'ngrok-skip-browser-warning': 'true',
      },
      pingInterval: const Duration(seconds: 20),
    );
  }

  // ================================================================
  // BAGIAN 4 - [Materi 12] Pelacak lari
  // ================================================================

  /// POST /api/me/runs: simpan satu lari (ringkasan + semua titik GPS).
  /// clientId yang sama boleh dikirim ulang: server tidak membuat data dobel.
  static Future<RunSummary> saveRun(NewRun run) async {
    final headers = await _authHeaders();
    final res = await _send(
      () => http.post(
        _uri('/me/runs'),
        headers: headers,
        body: jsonEncode(run.toJson()),
      ),
    );
    return RunSummary.fromJson(Map<String, dynamic>.from(res['data'] as Map));
  }

  /// GET /api/me/runs: riwayat lari saya + total.
  /// beforeId -> halaman berikutnya (lari yang lebih lama)
  static Future<RunHistoryPage> getRuns({int? beforeId, int limit = 20}) async {
    final headers = await _authHeaders();
    final query = <String, String>{
      'limit': '$limit',
      if (beforeId != null) 'before_id': '$beforeId',
    };
    final res = await _send(
      () => http.get(_uri('/me/runs', query), headers: headers),
    );
    return RunHistoryPage(
      items: (res['data'] as List)
          .map((item) => RunSummary.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList(),
      hasMore: res['has_more'] as bool? ?? false,
      totals: RunTotals.fromJson(
        res['summary'] == null
            ? null
            : Map<String, dynamic>.from(res['summary'] as Map),
      ),
    );
  }

  /// GET /api/me/runs/{id}: detail + jalur lengkap.
  static Future<RunDetail> getRun(int runId) async {
    final headers = await _authHeaders();
    final res = await _send(
      () => http.get(_uri('/me/runs/$runId'), headers: headers),
    );
    return RunDetail.fromJson(Map<String, dynamic>.from(res['data'] as Map));
  }

  /// DELETE /api/me/runs/{id}
  static Future<void> deleteRun(int runId) async {
    final headers = await _authHeaders();
    await _send(
      () => http.delete(_uri('/me/runs/$runId'), headers: headers),
    );
  }
}
