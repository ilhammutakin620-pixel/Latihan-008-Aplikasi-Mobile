import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:login_firebase/services/api_service.dart';

/// Halaman yang dibuka ketika notifikasi di-klik.
/// Menampilkan gambar notifikasi (jika ada), judul, isi pesan,
/// badge kategori, data tambahan payload, serta toggle Dark/Light mode.
class NotificationDetailScreen extends StatefulWidget {
  final Map<String, dynamic> data;

  const NotificationDetailScreen({super.key, required this.data});

  @override
  State<NotificationDetailScreen> createState() =>
      _NotificationDetailScreenState();
}

class _NotificationDetailScreenState extends State<NotificationDetailScreen> {
  bool _isDarkMode = true;

  @override
  void initState() {
    super.initState();
    _markAsReadIfNeeded();
  }

  Future<void> _markAsReadIfNeeded() async {
    if (FirebaseAuth.instance.currentUser == null) return;
    final rawId = widget.data['notification_id'] ?? widget.data['id'];
    final notifId = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
    if (notifId == null) return;

    try {
      await ApiService.markNotificationRead(notifId);
      debugPrint('[API] Notifikasi #$notifId ditandai sudah dibaca');
    } catch (e) {
      debugPrint('[API] Gagal menandai dibaca (#$notifId): $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final title = data['title']?.toString() ?? '-';
    final body = data['body']?.toString() ?? '-';
    final imageUrl =
        (data['image_url'] ?? data['image'])?.toString().trim() ?? '';
    final kategori = data['kategori']?.toString().trim() ?? '';
    final isPromo = kategori.toLowerCase() == 'promo';

    // Pisahkan field utama dari data payload tambahan
    final extraData = Map<String, dynamic>.from(data)
      ..remove('title')
      ..remove('body')
      ..remove('image_url')
      ..remove('image');

    final bgColor = _isDarkMode ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9);
    final cardColor = _isDarkMode ? const Color(0xFF1E293B) : Colors.white;
    final appBarColor = _isDarkMode ? const Color(0xFF0B1120) : const Color(0xFF1D4ED8);
    final textPrimary = _isDarkMode ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final textSecondary = _isDarkMode ? const Color(0xFF94A3B8) : const Color(0xFF475569);
    final accentColor = isPromo ? const Color(0xFF10B981) : const Color(0xFF38BDF8);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: appBarColor,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          'Detail Notifikasi',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        actions: [
          IconButton(
            tooltip: _isDarkMode ? 'Mode Terang' : 'Mode Gelap',
            icon: Icon(_isDarkMode ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
            onPressed: () => setState(() => _isDarkMode = !_isDarkMode),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Kartu utama notifikasi (gambar / ikon + judul + isi)
          Container(
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _isDarkMode
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.06),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: _isDarkMode ? 0.35 : 0.08),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (imageUrl.isNotEmpty)
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Image.network(
                      imageUrl,
                      fit: BoxFit.cover,
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;
                        return Container(
                          color: _isDarkMode ? const Color(0xFF0B1120) : Colors.grey.shade200,
                          child: const Center(child: CircularProgressIndicator()),
                        );
                      },
                      errorBuilder: (context, error, stack) => _buildHeaderIcon(
                        isPromo: isPromo,
                        accentColor: accentColor,
                        isDarkMode: _isDarkMode,
                      ),
                    ),
                  )
                else
                  _buildHeaderIcon(
                    isPromo: isPromo,
                    accentColor: accentColor,
                    isDarkMode: _isDarkMode,
                  ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (kategori.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: accentColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: accentColor.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isPromo
                                    ? Icons.shopping_cart_rounded
                                    : Icons.terminal_rounded,
                                size: 15,
                                color: accentColor,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                kategori.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.8,
                                  color: accentColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: textPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        body,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          color: textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Bagian Data Payload Tambahan
          Row(
            children: [
              Icon(Icons.data_object_rounded, size: 18, color: accentColor),
              const SizedBox(width: 8),
              Text(
                'Data Tambahan (Payload)',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          if (extraData.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                'Tidak ada data tambahan.',
                style: TextStyle(color: textSecondary),
              ),
            )
          else
            ...extraData.entries.map(
              (e) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _isDarkMode
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.05),
                  ),
                ),
                child: ListTile(
                  leading: Icon(Icons.label_important_rounded, color: accentColor),
                  title: Text(
                    e.key,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: textSecondary,
                    ),
                  ),
                  subtitle: Text(
                    e.value.toString(),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: textPrimary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeaderIcon({
    required bool isPromo,
    required Color accentColor,
    required bool isDarkMode,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 28),
      color: isDarkMode
          ? const Color(0xFF0B1120)
          : accentColor.withValues(alpha: 0.1),
      child: Icon(
        isPromo ? Icons.shopping_cart_rounded : Icons.notifications_active_rounded,
        size: 72,
        color: accentColor,
      ),
    );
  }
}
