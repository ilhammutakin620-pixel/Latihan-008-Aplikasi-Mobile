import 'package:flutter_test/flutter_test.dart';
import 'package:login_firebase/models/app_notification.dart';
import 'package:login_firebase/services/api_service.dart';

void main() {
  test('AppNotification.fromJson membaca semua field dengan benar', () {
    final n = AppNotification.fromJson({
      'id': 17,
      'title': 'Halo Mahasiswa',
      'body': 'Pengumuman UTS',
      'image_url': 'https://example.com/banner.jpg',
      'data': {'kategori': 'pengumuman'},
      'target_type': 'user',
      'created_at': '2026-12-21T14:05:00',
      'is_read': true,
      'read_at': '2026-12-21T14:10:00',
    });

    expect(n.id, 17);
    expect(n.title, 'Halo Mahasiswa');
    expect(n.isRead, isTrue);
    expect(n.data['kategori'], 'pengumuman');
  });

  test('AppNotification.toDetailMap menyiapkan payload detail notifikasi', () {
    final n = AppNotification.fromJson({
      'id': 21,
      'title': 'Promo',
      'body': 'Diskon buku',
      'image_url': null,
      'data': {'kategori': 'promo'},
      'target_type': 'all',
      'created_at': '2026-12-21T10:00:00',
      'is_read': false,
      'read_at': null,
    });

    final map = n.toDetailMap();
    expect(map['notification_id'], '21');
    expect(map['kategori'], 'promo');
    expect(map.containsKey('image_url'), isFalse);
  });

  test('ApiConfig.cleanBaseUrl tidak diakhiri slash', () {
    expect(ApiConfig.cleanBaseUrl.endsWith('/'), isFalse);
    expect(ApiConfig.cleanBaseUrl.isNotEmpty, isTrue);
  });
}
