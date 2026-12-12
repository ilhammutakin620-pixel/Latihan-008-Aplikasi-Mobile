import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:login_firebase/fcm_token_card.dart';
import 'package:login_firebase/notification_service.dart';
import 'package:login_firebase/pages/edit_profile_page.dart';
import 'package:login_firebase/pages/inbox_page.dart';
import 'package:login_firebase/pages/login_page.dart';
import 'package:login_firebase/services/api_service.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Map<String, dynamic>? _profile;
  int _unreadCount = 0;
  bool _isSyncing = true;
  bool _isLoggingOut = false;
  bool _deviceSynced = false;
  String? _syncError;

  @override
  void initState() {
    super.initState();
    NotificationService.incomingNotificationTick.addListener(_onIncomingNotif);
    _syncWithBackend();
  }

  @override
  void dispose() {
    NotificationService.incomingNotificationTick
        .removeListener(_onIncomingNotif);
    super.dispose();
  }

  void _onIncomingNotif() {
    _refreshUnreadCount();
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
          debugPrint('[API] Gagal daftarkan device: $e');
        }
      }

      // 3. Ambil jumlah notifikasi belum dibaca (GET /api/me/notifications)
      var unread = 0;
      try {
        final notifRes = await ApiService.getNotifications(limit: 1);
        unread = notifRes.unreadCount;
      } catch (e) {
        debugPrint('[API] Gagal ambil unread count: $e');
      }

      if (!mounted) return;
      setState(() {
        _profile = profile;
        _deviceSynced = deviceOk;
        _unreadCount = unread;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncError = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() => _isSyncing = false);
      }
    }
  }

  Future<void> _refreshUnreadCount() async {
    try {
      final res = await ApiService.getNotifications(limit: 1);
      if (!mounted) return;
      setState(() => _unreadCount = res.unreadCount);
    } catch (_) {}
  }

  Future<void> _openEditProfile() async {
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
  }

  Future<void> _openInbox() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const InboxPage()),
    );
    if (mounted) {
      await _refreshUnreadCount();
    }
  }

  Future<void> _logout() async {
    if (_isLoggingOut) return;
    setState(() => _isLoggingOut = true);

    try {
      // Hapus FCM token dari MySQL sebelum signOut Firebase (DELETE /api/me/devices/<token>)
      final token = await NotificationService.getFcmToken();
      if (token != null && token.isNotEmpty) {
        try {
          await ApiService.unregisterDevice(token);
        } catch (e) {
          debugPrint('[API] Gagal hapus device saat logout: $e');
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

  bool get _isProfileIncomplete {
    if (_profile == null) return false;
    bool empty(dynamic v) => v == null || v.toString().trim().isEmpty;
    return empty(_profile!['name']) ||
        empty(_profile!['nim']) ||
        empty(_profile!['prodi']);
  }

  String _initials(String? name, String? email) {
    final source = (name != null && name.trim().isNotEmpty)
        ? name.trim()
        : (email ?? 'U').trim();
    final parts = source.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return source.substring(0, source.length >= 2 ? 2 : 1).toUpperCase();
  }

  String _val(dynamic v) {
    if (v == null) return '-';
    final s = v.toString().trim();
    return s.isEmpty ? '-' : s;
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final colorScheme = Theme.of(context).colorScheme;

    final displayName = _profile?['name']?.toString().trim();
    final email = _profile?['email']?.toString() ?? user?.email ?? '-';
    final role = (_profile?['role']?.toString() ?? 'mahasiswa').toUpperCase();
    final photoUrl = _profile?['photo_url']?.toString().trim();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Dashboard',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        centerTitle: false,
        actions: [
          IconButton(
            tooltip: 'Kotak Masuk Notifikasi',
            onPressed: _openInbox,
            icon: Badge.count(
              count: _unreadCount,
              isLabelVisible: _unreadCount > 0,
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          IconButton(
            tooltip: 'Sinkronkan Ulang',
            onPressed: _isSyncing ? null : _syncWithBackend,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'Logout',
            icon: _isLoggingOut
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.logout_rounded),
            onPressed: _isLoggingOut ? null : _logout,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _syncWithBackend,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Banner peringatan jika profil belum lengkap
                  if (_isProfileIncomplete) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.amber.shade400),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            color: Colors.amber.shade800,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Lengkapi profil Anda',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Colors.amber.shade900,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Isi Nama, NIM, dan Prodi agar data sinkron di Web Admin.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.amber.shade900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: _openEditProfile,
                            child: const Text('Isi'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Banner error jika API / Ngrok gagal dihubungi
                  if (_syncError != null) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.red.shade300),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.cloud_off_rounded,
                                  color: Colors.red.shade700),
                              const SizedBox(width: 8),
                              Text(
                                'Gagal sinkronisasi ke REST API',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Colors.red.shade900,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _syncError!,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.red.shade900,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: _syncWithBackend,
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('Coba Lagi'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // Kartu Profil Utama
                  Card(
                    elevation: 3,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          CircleAvatar(
                            radius: 40,
                            backgroundColor: colorScheme.primaryContainer,
                            backgroundImage: (photoUrl != null &&
                                    photoUrl.startsWith('http'))
                                ? NetworkImage(photoUrl)
                                : null,
                            child: (photoUrl == null ||
                                    !photoUrl.startsWith('http'))
                                ? Text(
                                    _initials(displayName, email),
                                    style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.bold,
                                      color: colorScheme.onPrimaryContainer,
                                    ),
                                  )
                                : null,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            (displayName != null && displayName.isNotEmpty)
                                ? displayName
                                : 'Pengguna Baru',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            email,
                            style: TextStyle(
                              fontSize: 13,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            alignment: WrapAlignment.center,
                            children: [
                              _StatusChip(
                                icon: Icons.verified_user_outlined,
                                label: role,
                                bgColor: colorScheme.secondaryContainer,
                                fgColor: colorScheme.onSecondaryContainer,
                              ),
                              _StatusChip(
                                icon: _isSyncing
                                    ? Icons.sync_rounded
                                    : (_profile != null
                                        ? Icons.cloud_done_rounded
                                        : Icons.cloud_off_rounded),
                                label: _isSyncing
                                    ? 'Sinkronisasi...'
                                    : (_profile != null
                                        ? (_deviceSynced
                                            ? 'API & Device Aktif'
                                            : 'API Terhubung')
                                        : 'API Offline'),
                                bgColor: _profile != null
                                    ? Colors.green.shade50
                                    : Colors.orange.shade50,
                                fgColor: _profile != null
                                    ? Colors.green.shade800
                                    : Colors.orange.shade800,
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          const Divider(),

                          if (_isSyncing && _profile == null)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 20),
                              child: CircularProgressIndicator(),
                            )
                          else ...[
                            _ProfileRow(
                              icon: Icons.badge_outlined,
                              label: 'NIM',
                              value: _val(_profile?['nim']),
                            ),
                            _ProfileRow(
                              icon: Icons.school_outlined,
                              label: 'Program Studi',
                              value: _val(_profile?['prodi']),
                            ),
                            _ProfileRow(
                              icon: Icons.calendar_today_outlined,
                              label: 'Angkatan',
                              value: _val(_profile?['angkatan']),
                            ),
                            _ProfileRow(
                              icon: Icons.phone_outlined,
                              label: 'Nomor HP',
                              value: _val(_profile?['phone']),
                            ),
                            _ProfileRow(
                              icon: Icons.location_on_outlined,
                              label: 'Alamat',
                              value: _val(_profile?['alamat']),
                            ),
                            _ProfileRow(
                              icon: Icons.fingerprint_rounded,
                              label: 'Firebase UID',
                              value: user?.uid ?? '-',
                              smallValue: true,
                            ),
                          ],

                          const SizedBox(height: 18),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.tonalIcon(
                                  onPressed: _openEditProfile,
                                  icon: const Icon(Icons.edit_outlined),
                                  label: const Text('Ubah Profil'),
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: _openInbox,
                                  icon: const Icon(Icons.inbox_rounded),
                                  label: Text(
                                    _unreadCount > 0
                                        ? 'Kotak Masuk ($_unreadCount)'
                                        : 'Kotak Masuk',
                                  ),
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: _isLoggingOut ? null : _logout,
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.red.shade700,
                              minimumSize: const Size.fromHeight(46),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(Icons.logout_rounded),
                            label: Text(
                              _isLoggingOut
                                  ? 'Memproses Logout...'
                                  : 'Keluar (Sign Out)',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),
                  const FcmTokenCard(),
                  const SizedBox(height: 16),
                  const _TopicSubscriptionCard(),
                  const SizedBox(height: 16),
                  Center(
                    child: Text(
                      'API: ${ApiConfig.cleanBaseUrl}',
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.outline,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color bgColor;
  final Color fgColor;

  const _StatusChip({
    required this.icon,
    required this.label,
    required this.bgColor,
    required this.fgColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fgColor),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: fgColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final bool smallValue;

  const _ProfileRow({
    required this.icon,
    required this.label,
    required this.value,
    this.smallValue = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 12),
          SizedBox(
            width: 108,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: smallValue ? 11.5 : 13.5,
                fontWeight: FontWeight.w600,
              ),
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
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Langganan Topic: "kelas"',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 6),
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
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _isLoading || _isSubscribed
                        ? null
                        : () => _setSubscription(true),
                    icon: const Icon(Icons.notifications_active),
                    label: const Text('Subscribe'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isLoading || !_isSubscribed
                        ? null
                        : () => _setSubscription(false),
                    icon: const Icon(Icons.notifications_off),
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
