import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:login_firebase/fcm_token_card.dart';
import 'package:login_firebase/models/activity.dart';
import 'package:login_firebase/models/app_notification.dart';
import 'package:login_firebase/models/chat.dart';
import 'package:login_firebase/models/run.dart';
import 'package:login_firebase/notification_detail_screen.dart';
import 'package:login_firebase/notification_service.dart';
import 'package:login_firebase/pages/edit_profile_page.dart';
import 'package:login_firebase/pages/inbox_page.dart';
import 'package:login_firebase/pages/login_page.dart';
import 'package:login_firebase/screens/chat_list_screen.dart';
import 'package:login_firebase/screens/chat_room_screen.dart';
import 'package:login_firebase/screens/contacts_screen.dart';
import 'package:login_firebase/screens/run_history_screen.dart';
import 'package:login_firebase/screens/run_screen.dart';
import 'package:login_firebase/services/api_service.dart';
import 'package:login_firebase/widgets/chat_widgets.dart';
import 'package:login_firebase/widgets/dashboard_widgets.dart';

/// Dashboard setelah login.
///
/// Saat dibuka:
///   1. POST /api/me/login         → user tercatat di MySQL, profil diambil
///   2. POST /api/me/devices       → FCM token HP ini didaftarkan ke backend
///   3. GET  /api/me/notifications → notifikasi terbaru + jumlah belum dibaca
///   4. GET  /api/me/chats         → daftar chat + jumlah pesan belum dibaca ([Materi 10])
///   5. GET  /api/me/runs?limit=1  → total jarak lari untuk kartu Lari ([Materi 12])
///
/// [Materi 10] Tampilan ala WhatsApp: sapaan, kartu Chat, Statistik,
/// Aktivitas Terbaru, dan Aksi Cepat. Info akun, FCM token, & Logout di menu (i).
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Map<String, dynamic>? _profile;
  List<AppNotification> _notifications = const [];
  int _unread = 0;
  ChatList? _chats;
  RunTotals? _runTotals; // [Materi 12] total lari untuk kartu Lari

  bool _isSyncing = true;
  bool _isLoggingOut = false;
  bool _deviceSynced = false;
  String? _syncError;

  StreamSubscription? _messagesSub;
  Timer? _refreshTimer;

  int get _chatUnread => _chats?.totalUnread ?? 0;

  @override
  void initState() {
    super.initState();
    _syncWithBackend();
    // Abaikan sinyal mengetik agar Dashboard tidak reload berulang
    _messagesSub = NotificationService.onForegroundMessage.listen((message) {
      if (message.data['type'] == 'typing') return;
      _loadUnread();
    });
    // [Materi 10] Segarkan ringkasan setiap 30 detik (sekaligus menjaga status "Online")
    _refreshTimer =
        Timer.periodic(const Duration(seconds: 30), (_) => _loadUnread());
  }

  @override
  void dispose() {
    _messagesSub?.cancel();
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _syncWithBackend() async {
    setState(() {
      _isSyncing = true;
      _syncError = null;
    });

    try {
      // 1. Sinkronisasi akun Firebase ke tabel users MySQL (POST /api/me/login)
      final profile = await ApiService.syncLogin();

      // 2. Daftarkan FCM token perangkat otomatis (POST /api/me/devices)
      var deviceOk = false;
      final token = await NotificationService.getFcmToken();
      if (token != null && token.isNotEmpty) {
        try {
          await ApiService.registerDevice(token);
          deviceOk = true;
        } catch (e) {
          debugPrint('[API] Gagal mendaftarkan device: $e');
        }
      }

      if (!mounted) return;
      setState(() {
        _profile = profile;
        _deviceSynced = deviceOk;
        _isSyncing = false;
      });

      // 3 & 4. Muat notifikasi terbaru & daftar chat untuk badge, statistik, aktivitas
      await _loadUnread();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncError = e.toString();
        _isSyncing = false;
      });
    }
  }

  /// Muat notifikasi & chat (untuk badge, statistik, dan aktivitas terbaru).
  Future<void> _loadUnread() async {
    try {
      final page = await ApiService.getNotifications(limit: 20);
      if (mounted) {
        setState(() {
          _notifications = page.notifications;
          _unread = page.unreadCount;
        });
      }
    } on ApiException catch (e) {
      debugPrint('[API] Gagal memuat notifikasi: $e');
    } catch (e) {
      debugPrint('[API] Gagal memuat notifikasi: $e');
    }

    // [Materi 10] badge & daftar chat
    try {
      final chats = await ApiService.getChats();
      if (mounted) setState(() => _chats = chats);
    } on ApiException catch (e) {
      debugPrint('[API] Gagal memuat jumlah chat belum dibaca: $e');
    } catch (e) {
      debugPrint('[API] Gagal memuat jumlah chat belum dibaca: $e');
    }

    // [Materi 12] total lari (cukup 1 lari, yang dibutuhkan hanya summary)
    try {
      final runs = await ApiService.getRuns(limit: 1);
      if (mounted) setState(() => _runTotals = runs.totals);
    } on ApiException catch (e) {
      debugPrint('[API] Gagal memuat ringkasan lari: $e');
    } catch (e) {
      debugPrint('[API] Gagal memuat ringkasan lari: $e');
    }
  }

  Future<void> _logout() async {
    if (_isLoggingOut) return;
    setState(() => _isLoggingOut = true);

    try {
      // Hapus token dari backend agar HP ini tidak menerima notifikasi user ini lagi
      final token = await NotificationService.getFcmToken();
      if (token != null && token.isNotEmpty) {
        try {
          await ApiService.unregisterDevice(token);
        } catch (e) {
          debugPrint('[API] Gagal menghapus device: $e');
        }
      }
      await FirebaseAuth.instance.signOut();
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const MyLogin()),
      );
    } finally {
      if (mounted) setState(() => _isLoggingOut = false);
    }
  }

  // -------------------------------------------------------------- NAVIGASI

  /// Buka halaman lain, lalu muat ulang ringkasan saat kembali.
  Future<void> _go(Widget page) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => page),
    );
    if (mounted) await _loadUnread();
  }

  Future<void> _openProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    final initial = _profile ?? {'email': user?.email ?? ''};
    final updated = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => EditProfilePage(initialProfile: initial),
      ),
    );
    if (updated != null && mounted) {
      setState(() {
        _profile = updated;
        _syncError = null;
      });
    }
    if (mounted) await _loadUnread();
  }

  Future<void> _openInbox() => _go(const InboxPage());

  /// [Materi 10]
  Future<void> _openChats() => _go(const ChatListScreen());

  /// [Materi 12]
  Future<void> _openRun() => _go(const RunScreen());
  Future<void> _openRunHistory() => _go(const RunHistoryScreen());

  Future<void> _openActivity(RecentActivity a) {
    if (a.kind == ActivityKind.chat) {
      final c = a.chat!;
      return _go(
        ChatRoomScreen(
          chatId: c.id,
          title: c.title,
          chatType: c.type,
          avatarSeed: c.peer?.id ?? c.id,
        ),
      );
    }
    return _go(NotificationDetailScreen(data: a.notification!.toDetailMap()));
  }

  Future<void> _markAllRead() async {
    try {
      await ApiService.markAllNotificationsRead();
      await _loadUnread();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Semua notifikasi ditandai sudah dibaca')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  String _val(dynamic v) {
    if (v == null) return '-';
    final s = v.toString().trim();
    return s.isEmpty ? '-' : s;
  }

  String get _displayName {
    final name = _profile?['name']?.toString().trim();
    if (name != null && name.isNotEmpty) return name;
    final email = _profile?['email']?.toString() ??
        FirebaseAuth.instance.currentUser?.email ??
        'Mahasiswa';
    return email;
  }

  bool get _isProfileComplete {
    if (_profile == null) return false;
    bool filled(dynamic v) => v != null && v.toString().trim().isNotEmpty;
    return filled(_profile!['nim']) && filled(_profile!['prodi']);
  }

  int get _userSeed => (_profile?['id'] as num?)?.toInt() ?? 1;

  /// Menu (i): info akun lengkap, status API, FCM token (uji Postman), Topic, & Logout
  void _showInfo() {
    final user = FirebaseAuth.instance.currentUser;
    final email = _profile?['email']?.toString() ?? user?.email ?? '-';
    final role = _profile?['role']?.toString() ?? 'mahasiswa';

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(
                  _displayName,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text('$email • $role'),
                trailing: Chip(
                  label: Text(
                    _deviceSynced ? 'Device Aktif' : 'API Aktif',
                    style: const TextStyle(fontSize: 11),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ),
              const Divider(height: 1),
              ListTile(
                dense: true,
                leading: const Icon(Icons.badge_outlined),
                title: const Text('NIM / Prodi / Angkatan'),
                subtitle: Text(
                  '${_val(_profile?['nim'])} • ${_val(_profile?['prodi'])} • ${_val(_profile?['angkatan'])}',
                ),
              ),
              ListTile(
                dense: true,
                leading: const Icon(Icons.phone_outlined),
                title: const Text('Nomor HP & Alamat'),
                subtitle: Text(
                  '${_val(_profile?['phone'])} • ${_val(_profile?['alamat'])}',
                ),
              ),
              const ExpansionTile(
                leading: Icon(Icons.vpn_key_outlined),
                title: Text('Info teknis: FCM Token'),
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: FcmTokenCard(),
                  ),
                ],
              ),
              const ExpansionTile(
                leading: Icon(Icons.topic_outlined),
                title: Text('Langganan Topic: "kelas"'),
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: _TopicSubscriptionCard(),
                  ),
                ],
              ),
              ListTile(
                dense: true,
                leading: const Icon(Icons.link_outlined),
                title: const Text('Server API'),
                subtitle: Text(
                  ApiConfig.cleanBaseUrl,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.logout, color: Colors.red),
                title: const Text(
                  'Logout',
                  style: TextStyle(
                    color: Colors.red,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _logout();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------- TAMPILAN

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        actions: [
          // [Materi 10] tombol chat + jumlah pesan belum dibaca
          IconButton(
            tooltip: 'Chat',
            onPressed: _openChats,
            icon: Badge(
              isLabelVisible: _chatUnread > 0,
              backgroundColor: ChatColors.accent,
              label: Text('$_chatUnread'),
              child: const Icon(Icons.chat),
            ),
          ),
          IconButton(
            tooltip: 'Info & Logout',
            onPressed: _showInfo,
            icon: const Icon(Icons.info_outline),
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isSyncing && _profile == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_syncError != null && _profile == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 64, color: Colors.grey),
              const SizedBox(height: 12),
              Text(_syncError!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: _syncWithBackend,
                child: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );
    }

    final activities = RecentActivity.merge(
      chats: _chats?.items ?? const [],
      notifications: _notifications,
    );

    return SafeArea(
      top: false,
      child: RefreshIndicator(
        onRefresh: _syncWithBackend,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
          _header(),
          const SizedBox(height: 16),

          // [Materi 10] kartu Chat
          Semantics(
            identifier: 'card_chat',
            child: DashboardCard(
              onTap: _openChats,
              child: Row(
                children: [
                  const IconBubble(icon: Icons.chat),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Chat',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          _chatUnread > 0
                              ? '$_chatUnread pesan belum dibaca'
                              : 'Kirim pesan ke teman & dosen',
                          style: const TextStyle(color: Colors.black54),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: Colors.black45),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),
          // [Materi 12] kartu Lari: buka pelacak, atau langsung ke Riwayat
          Semantics(
            identifier: 'card_lari',
            child: DashboardCard(
              onTap: _openRun,
              child: Row(
                children: [
                  IconBubble(icon: Icons.directions_run, color: Colors.deepOrange.shade700),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Lari',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                        Text(
                          (_runTotals?.totalRuns ?? 0) > 0
                              ? 'Total ${formatJarak(_runTotals!.totalDistanceM)} km • ${_runTotals!.totalRuns} lari'
                              : 'Lacak jarak, waktu & pace lari Anda',
                          style: const TextStyle(color: Colors.black54),
                        ),
                      ],
                    ),
                  ),
                  Semantics(
                    identifier: 'btn_riwayat_lari',
                    child: TextButton(onPressed: _openRunHistory, child: const Text('Riwayat')),
                  ),
                ],
              ),
            ),
          ),

          const SectionTitle('Statistik'),
          Row(
            children: [
              Expanded(
                child: StatCard(
                  icon: Icons.bar_chart,
                  value: '$_chatUnread',
                  label: 'Pesan belum dibaca',
                  caption: '${_chats?.items.length ?? 0} percakapan',
                  onTap: _openChats,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: StatCard(
                  icon: Icons.insights,
                  color: Colors.orange.shade800,
                  value: '$_unread',
                  label: 'Notifikasi baru',
                  caption: '${_notifications.length} notifikasi terakhir',
                  onTap: _openInbox,
                ),
              ),
            ],
          ),

          const SectionTitle('Aktivitas Terbaru'),
          DashboardCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: activities.isEmpty
                ? const ListTile(
                    leading: Icon(Icons.schedule),
                    title: Text('Belum ada aktivitas'),
                    subtitle: Text('Pesan & notifikasi terbaru akan muncul di sini'),
                  )
                : Column(
                    children: [
                      for (final a in activities)
                        ActivityTile(
                          activity: a,
                          onTap: () => _openActivity(a),
                        ),
                    ],
                  ),
          ),

          const SectionTitle('Aksi Cepat'),
          Row(
            children: [
              Expanded(
                child: QuickAction(
                  icon: Icons.edit_note,
                  label: 'Ubah\nProfil',
                  onTap: _openProfile,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: QuickAction(
                  icon: Icons.inbox_outlined,
                  label: 'Kotak\nMasuk',
                  onTap: _openInbox,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: QuickAction(
                  icon: Icons.add_comment_outlined,
                  label: 'Chat\nBaru',
                  onTap: () => _go(const ContactsScreen()),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: QuickAction(
                  icon: Icons.done_all,
                  label: 'Tandai\nDibaca',
                  onTap: _markAllRead,
                ),
              ),
            ],
          ),
        ],
      ),
    ),
    );
  }

  /// Sapaan: foto/inisial, "Halo, Nama", dan NIM • prodi (atau ajakan melengkapi profil)
  Widget _header() {
    final user = FirebaseAuth.instance.currentUser;
    final rawPhoto =
        _profile?['photo_url']?.toString().trim() ?? user?.photoURL?.trim();
    final photo =
        (rawPhoto != null && rawPhoto.startsWith('http')) ? rawPhoto : null;
    final firstName = _displayName.split(' ').first;
    final complete = _isProfileComplete;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: _openProfile,
      child: Row(
        children: [
          photo != null
              ? CircleAvatar(radius: 30, backgroundImage: NetworkImage(photo))
              : ChatAvatar(name: _displayName, seed: _userSeed, radius: 30),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Halo, $firstName',
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  complete
                      ? '${_profile!['nim']} • ${_profile!['prodi']}'
                      : 'Lengkapi profil Anda (NIM & prodi)',
                  style: TextStyle(
                    color: complete ? Colors.black54 : Colors.orange.shade800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TopicSubscriptionCard extends StatefulWidget {
  const _TopicSubscriptionCard();

  @override
  State<_TopicSubscriptionCard> createState() => _TopicSubscriptionCardState();
}

class _TopicSubscriptionCardState extends State<_TopicSubscriptionCard> {
  bool _isSubscribed = true;
  bool _isLoading = false;

  Future<void> _setSubscription(bool subscribe) async {
    setState(() => _isLoading = true);
    try {
      if (subscribe) {
        await FirebaseMessaging.instance.subscribeToTopic('kelas');
      } else {
        await FirebaseMessaging.instance.unsubscribeFromTopic('kelas');
      }
      if (!mounted) return;
      setState(() => _isSubscribed = subscribe);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            subscribe
                ? 'Berhasil subscribe ke topic "kelas"'
                : 'Berhasil unsubscribe dari topic "kelas"',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengubah topic: $e')),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _isSubscribed
                  ? 'Status: Terdaftar (Subscribed)'
                  : 'Status: Tidak Terdaftar (Unsubscribed)',
              style: TextStyle(
                color:
                    _isSubscribed ? Colors.green.shade700 : Colors.red.shade700,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _isLoading || _isSubscribed
                        ? null
                        : () => _setSubscription(true),
                    icon: const Icon(Icons.notifications_active, size: 18),
                    label: const Text('Subscribe'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isLoading || !_isSubscribed
                        ? null
                        : () => _setSubscription(false),
                    icon: const Icon(Icons.notifications_off, size: 18),
                    label: const Text('Unsubscribe'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
