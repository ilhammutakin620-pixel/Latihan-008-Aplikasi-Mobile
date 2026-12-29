// [Materi 10] Unit test model & format waktu chat.
// Jalankan: flutter test test/chat_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:login_firebase/models/activity.dart';
import 'package:login_firebase/models/app_notification.dart';
import 'package:login_firebase/models/chat.dart';
import 'package:login_firebase/screens/chat_room_screen.dart';
import 'package:login_firebase/services/api_service.dart';
import 'package:login_firebase/utils/chat_format.dart';
import 'package:login_firebase/widgets/chat_widgets.dart';

void main() {
  group('ChatMessage', () {
    final json = {
      'id': 12,
      'conversation_id': 3,
      'sender_id': 6,
      'sender_name': 'Ani',
      'body': 'Halo 👋',
      'client_id': 'abc-1',
      'created_at': '2026-12-21T14:05:00',
      'is_mine': true,
    };

    test('fromJson membaca semua field', () {
      final m = ChatMessage.fromJson(json);
      expect(m.id, 12);
      expect(m.body, 'Halo 👋');
      expect(m.isMine, isTrue);
      expect(m.createdAt, DateTime(2026, 12, 21, 14, 5));
    });

    test('status centang dihitung dari progres lawan', () {
      final m = ChatMessage.fromJson(json);
      expect(m.statusWith(deliveredUpTo: 0, readUpTo: 0), MessageStatus.sent);
      expect(
        m.statusWith(deliveredUpTo: 12, readUpTo: 0),
        MessageStatus.delivered,
      );
      expect(
        m.statusWith(deliveredUpTo: 20, readUpTo: 15),
        MessageStatus.read,
      );
    });

    test('pesan pending & gagal', () {
      final p = ChatMessage.pending(conversationId: 3, body: 'x', clientId: 'c1');
      expect(p.id, isNull);
      expect(
        p.statusWith(deliveredUpTo: 99, readUpTo: 99),
        MessageStatus.sending,
      );
      final failed = p.copyWith(localStatus: MessageStatus.failed);
      expect(
        failed.statusWith(deliveredUpTo: 0, readUpTo: 0),
        MessageStatus.failed,
      );
      expect(failed.clientId, 'c1');
    });
  });

  test('Conversation.fromJson + status pesan terakhir', () {
    final c = Conversation.fromJson({
      'id': 3,
      'type': 'private',
      'title': 'Sari Dewi',
      'peer': {
        'id': 2,
        'name': 'Sari Dewi',
        'email': 'sari@kampus.ac.id',
        'role': 'mahasiswa',
      },
      'last_message': {
        'id': 40,
        'conversation_id': 3,
        'sender_id': 1,
        'body': 'Oke',
        'client_id': null,
        'created_at': '2026-12-21T09:00:00',
        'is_mine': true,
      },
      'unread_count': 2,
      'delivered_up_to': 40,
      'read_up_to': 39,
    });
    expect(c.peer!.displayName, 'Sari Dewi');
    expect(c.unreadCount, 2);
    expect(c.lastMessageStatus, MessageStatus.delivered);
  });

  group('format waktu', () {
    final now = DateTime(2026, 12, 21, 15, 0);

    test('daftar chat', () {
      expect(formatWaktuDaftar(DateTime(2026, 12, 21, 9, 5), now: now), '09:05');
      expect(
        formatWaktuDaftar(DateTime(2026, 12, 20, 23, 0), now: now),
        'Kemarin',
      );
      expect(
        formatWaktuDaftar(DateTime(2026, 12, 1, 8, 0), now: now),
        '01/12/26',
      );
    });

    test('label tanggal', () {
      expect(formatLabelTanggal(DateTime(2026, 12, 21), now: now), 'Hari ini');
      expect(formatLabelTanggal(DateTime(2026, 12, 20), now: now), 'Kemarin');
      expect(
        formatLabelTanggal(DateTime(2026, 8, 17), now: now),
        '17 Agustus 2026',
      );
    });
  });

  group('status online', () {
    final now = DateTime(2026, 12, 21, 15, 0);

    test('ChatUser.fromJson membaca phone, last_seen_at, is_online', () {
      final u = ChatUser.fromJson({
        'id': 2,
        'name': 'Sari',
        'email': 's@k.id',
        'role': 'mahasiswa',
        'phone': '0812',
        'last_seen_at': '2026-12-21T14:05:00',
        'is_online': true,
      });
      expect(u.phone, '0812');
      expect(u.isOnline, isTrue);
      expect(u.lastSeenAt, DateTime(2026, 12, 21, 14, 5));
    });

    test('teks status di AppBar', () {
      expect(formatStatusOnline(isOnline: true, now: now), 'Online');
      expect(formatStatusOnline(isOnline: false, now: now), isNull);
      expect(
        formatStatusOnline(
          isOnline: false,
          lastSeenAt: DateTime(2026, 12, 21, 14, 5),
          now: now,
        ),
        'terakhir dilihat hari ini 14:05',
      );
      expect(
        formatStatusOnline(
          isOnline: false,
          lastSeenAt: DateTime(2026, 12, 20, 9, 10),
          now: now,
        ),
        'terakhir dilihat kemarin 09:10',
      );
      expect(
        formatStatusOnline(
          isOnline: false,
          lastSeenAt: DateTime(2026, 11, 2, 8, 0),
          now: now,
        ),
        'terakhir dilihat 02/11/26',
      );
    });
  });

  Conversation chat(
    int id,
    String title,
    String body,
    DateTime t, {
    int unread = 0,
    bool mine = false,
  }) =>
      Conversation(
        id: id,
        type: 'private',
        title: title,
        unreadCount: unread,
        lastMessage: ChatMessage(
          id: id * 10,
          conversationId: id,
          senderId: 1,
          body: body,
          createdAt: t,
          isMine: mine,
        ),
      );

  test('pencarian daftar chat (nama atau isi pesan, tanpa beda huruf besar/kecil)', () {
    final c = chat(1, 'Sari Dewi', 'Oke, siap!', DateTime(2026, 12, 21));
    expect(c.matches(''), isTrue);
    expect(c.matches('sari'), isTrue);
    expect(c.matches('SIAP'), isTrue);
    expect(c.matches('hendra'), isFalse);
  });

  test('Aktivitas Terbaru: gabung chat + notifikasi, terbaru dulu, maks 3', () {
    AppNotification notif(int id, DateTime t, {bool read = false}) =>
        AppNotification.fromJson({
          'id': id,
          'title': 'Notif $id',
          'body': 'Isi',
          'image_url': null,
          'data': {},
          'target_type': 'user',
          'created_at': t.toIso8601String(),
          'is_read': read,
          'read_at': null,
        });
    final list = RecentActivity.merge(
      chats: [
        chat(1, 'Sari', 'Oke', DateTime(2026, 12, 21, 14, 5), mine: true),
        chat(2, 'Hendra', 'Pak, izin', DateTime(2026, 12, 20, 9, 0), unread: 3),
      ],
      notifications: [
        notif(7, DateTime(2026, 12, 21, 10, 0)),
        notif(8, DateTime(2026, 12, 19), read: true),
      ],
    );
    expect(list.map((a) => a.title), ['Sari', 'Notif 7', 'Hendra']);
    expect(list.first.subtitle, 'Anda: Oke');
    expect(list.first.kind, ActivityKind.chat);
    expect(list[2].unread, isTrue);
  });

  testWidgets('MessageBubble: pesan pendek & panjang tanpa overflow', (tester) async {
    ChatMessage m(String body, bool mine) => ChatMessage(
          id: 1,
          conversationId: 1,
          senderId: 1,
          body: body,
          createdAt: DateTime(2026, 12, 21, 14, 3),
          isMine: mine,
        );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              MessageBubble(message: m('Halo Ani', false)),
              MessageBubble(
                message: m('Oke, siap!', true),
                status: MessageStatus.read,
              ),
              MessageBubble(
                message: m('Pesan panjang ' * 30, true),
                status: MessageStatus.sent,
                showTail: false,
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('14:03'), findsNWidgets(3));
    expect(find.byIcon(Icons.done_all), findsOneWidget);
    expect(tester.takeException(), isNull); // tidak ada error layout
  });

  group('Latihan A: batas karakter input', () {
    testWidgets('hanya tampil saat sisa < 100 karakter', (tester) async {
      final ctrl = TextEditingController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TextField(
              controller: ctrl,
              maxLength: 2000,
              buildCounter: buildChatInputCounter,
            ),
          ),
        ),
      );

      // 1900 karakter -> sisa 100 -> belum tampil
      ctrl.text = 'a' * 1900;
      await tester.pump();
      expect(find.textContaining('Sisa'), findsNothing);

      // 1950 karakter -> sisa 50 -> tampil
      ctrl.text = 'a' * 1950;
      await tester.pump();
      expect(find.text('Sisa 50 karakter'), findsOneWidget);

      // 2000 karakter -> sisa 0 -> tampil
      ctrl.text = 'a' * 2000;
      await tester.pump();
      expect(find.text('Sisa 0 karakter'), findsOneWidget);
    });
  });

  group('Latihan B: hapus pesan', () {
    final now = DateTime(2026, 12, 22, 15, 0);

    test('fromJson membaca deleted_at dan mengganti isi pesan', () {
      final m = ChatMessage.fromJson({
        'id': 77,
        'conversation_id': 3,
        'sender_id': 6,
        'sender_name': 'Ani',
        'body': 'Teks lama',
        'client_id': 'c-77',
        'created_at': '2026-12-22T14:30:00',
        'deleted_at': '2026-12-22T14:45:00',
        'is_mine': true,
      });
      expect(m.isDeleted, isTrue);
      expect(m.body, ChatMessage.deletedText);
      expect(m.canDelete(now: now), isFalse);
    });

    test('canDelete hanya true untuk pesan sendiri <= 1 jam dan belum dihapus', () {
      ChatMessage msg({
        int? id = 10,
        required DateTime createdAt,
        bool isMine = true,
        DateTime? deletedAt,
      }) =>
          ChatMessage(
            id: id,
            conversationId: 1,
            senderId: 1,
            body: 'Tes',
            createdAt: createdAt,
            deletedAt: deletedAt,
            isMine: isMine,
          );

      // 30 menit lalu, milik sendiri -> boleh
      expect(msg(createdAt: DateTime(2026, 12, 22, 14, 30)).canDelete(now: now), isTrue);
      // Tepat 1 jam lalu -> boleh
      expect(msg(createdAt: DateTime(2026, 12, 22, 14, 0)).canDelete(now: now), isTrue);
      // 61 menit lalu -> tidak boleh
      expect(msg(createdAt: DateTime(2026, 12, 22, 13, 59)).canDelete(now: now), isFalse);
      // Pesan lawan -> tidak boleh
      expect(
        msg(createdAt: DateTime(2026, 12, 22, 14, 55), isMine: false).canDelete(now: now),
        isFalse,
      );
      // Pesan pending (belum punya id) -> tidak boleh
      expect(
        msg(id: null, createdAt: DateTime(2026, 12, 22, 14, 59)).canDelete(now: now),
        isFalse,
      );
    });

    testWidgets('MessageBubble menampilkan state pesan terhapus dan long press', (tester) async {
      var longPressed = false;
      final activeMsg = ChatMessage(
        id: 1,
        conversationId: 1,
        senderId: 1,
        body: 'Bisa dihapus',
        createdAt: DateTime(2026, 12, 22, 14, 55),
        isMine: true,
      );
      final deletedMsg = ChatMessage(
        id: 2,
        conversationId: 1,
        senderId: 1,
        body: ChatMessage.deletedText,
        createdAt: DateTime(2026, 12, 22, 14, 56),
        deletedAt: DateTime(2026, 12, 22, 14, 57),
        isMine: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                MessageBubble(
                  message: activeMsg,
                  status: MessageStatus.sent,
                  onLongPress: () => longPressed = true,
                ),
                MessageBubble(
                  message: deletedMsg,
                  status: MessageStatus.read,
                ),
              ],
            ),
          ),
        ),
      );

      await tester.longPress(
        find.textContaining('Bisa dihapus', findRichText: true),
      );
      expect(longPressed, isTrue);
      expect(
        find.textContaining(ChatMessage.deletedText, findRichText: true),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.block), findsOneWidget);
      // Pesan terhapus tidak menampilkan centang status baca
      expect(find.byIcon(Icons.done_all), findsNothing);
    });
  });

  test('Latihan C: MessagePage menyimpan deletedIds dan peerTyping', () {
    const page = MessagePage(
      messages: [],
      deliveredUpTo: 10,
      readUpTo: 8,
      hasMore: false,
      deletedIds: [3, 5],
      peerTyping: true,
    );
    expect(page.deletedIds, [3, 5]);
    expect(page.peerTyping, isTrue);
  });

  group('Latihan D: grup chat', () {
    test('Conversation.fromJson mengenali grup dan jumlah anggota', () {
      final g = Conversation.fromJson({
        'id': 9,
        'type': 'group',
        'title': 'Kelas Mobile A',
        'peer': null,
        'member_count': 4,
        'last_message': null,
        'unread_count': 0,
        'delivered_up_to': 0,
        'read_up_to': 0,
      });
      expect(g.isGroup, isTrue);
      expect(g.memberCount, 4);
      expect(g.title, 'Kelas Mobile A');
    });

    testWidgets('MessageBubble menampilkan nama pengirim hanya untuk pesan lawan di grup', (tester) async {
      final peerMsg = ChatMessage(
        id: 1,
        conversationId: 9,
        senderId: 2,
        senderName: 'Budi Santoso',
        body: 'Halo grup',
        createdAt: DateTime(2026, 12, 22, 10, 0),
        isMine: false,
      );
      final myMsg = ChatMessage(
        id: 2,
        conversationId: 9,
        senderId: 1,
        senderName: 'Ilham',
        body: 'Siap',
        createdAt: DateTime(2026, 12, 22, 10, 1),
        isMine: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                MessageBubble(message: peerMsg, showSenderName: true),
                MessageBubble(
                  message: myMsg,
                  status: MessageStatus.sent,
                  showSenderName: true,
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Budi Santoso'), findsOneWidget);
      expect(find.text('Ilham'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('Latihan E: kirim gambar', () {
    test('ChatMessage.fromJson membaca image_url dan previewText', () {
      final imgOnly = ChatMessage.fromJson({
        'id': 31,
        'conversation_id': 5,
        'sender_id': 1,
        'sender_name': 'Ilham',
        'body': '',
        'image_url': '/uploads/chat/abc.png',
        'client_id': 'img-1',
        'created_at': '2026-12-22T11:00:00',
        'is_mine': true,
      });
      expect(imgOnly.hasImage, isTrue);
      expect(imgOnly.previewText, '[Gambar]');

      final withCaption = imgOnly.copyWith(body: 'Catatan papan');
      expect(withCaption.previewText, '[Gambar] Catatan papan');

      final deletedImg = ChatMessage.fromJson({
        'id': 32,
        'conversation_id': 5,
        'sender_id': 1,
        'body': 'Catatan papan',
        'image_url': '/uploads/chat/abc.png',
        'created_at': '2026-12-22T11:00:00',
        'deleted_at': '2026-12-22T11:05:00',
        'is_mine': true,
      });
      expect(deletedImg.hasImage, isFalse);
      expect(deletedImg.imageUrl, isNull);
      expect(deletedImg.previewText, ChatMessage.deletedText);
    });

    test('ApiConfig.resolveUrl mengubah path relatif ke URL origin server', () {
      final resolved = ApiConfig.resolveUrl('/uploads/chat/test.jpg');
      expect(resolved.endsWith('/uploads/chat/test.jpg'), isTrue);
      expect(resolved.contains('/api/uploads'), isFalse);
      expect(
        ApiConfig.resolveUrl('https://cdn.example.com/a.jpg'),
        'https://cdn.example.com/a.jpg',
      );
    });
  });

  test('Latihan F: ApiConfig.chatWebSocketUri memakai ws/wss tanpa /api', () {
    final uri = ApiConfig.chatWebSocketUri(5, 'token123');
    expect(uri.scheme == 'ws' || uri.scheme == 'wss', isTrue);
    expect(uri.path, '/ws/chats/5');
    expect(uri.queryParameters['token'], 'token123');
  });
}
