import 'dart:async';

import 'package:flutter/material.dart';
import 'package:login_firebase/models/chat.dart';
import 'package:login_firebase/screens/chat_room_screen.dart';
import 'package:login_firebase/screens/create_group_screen.dart';
import 'package:login_firebase/services/api_service.dart';
import 'package:login_firebase/widgets/chat_widgets.dart';

/// [Materi 10] Pilih kontak untuk memulai chat → GET /api/me/contacts
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  late Future<List<ChatUser>> _future;
  String _lastSearch = '';
  Timer? _debounce;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _future = ApiService.getContacts();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  /// Cari setelah user berhenti mengetik 400 ms (tidak request di setiap huruf)
  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      _lastSearch = text.trim();
      setState(() => _future = ApiService.getContacts(search: _lastSearch));
    });
  }

  void _retry() {
    setState(() => _future = ApiService.getContacts(search: _lastSearch));
  }

  String _formatRole(String role) {
    final trimmed = role.trim();
    if (trimmed.isEmpty) return '';
    return '${trimmed[0].toUpperCase()}${trimmed.substring(1)}';
  }

  Future<void> _start(ChatUser user) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      // POST /api/me/chats → dapat id chat (lama atau baru)
      final chat = await ApiService.openChat(user.id);
      if (!mounted) return;
      // pushReplacement: tombol kembali dari ruang chat langsung ke daftar chat
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ChatRoomScreen(
            chatId: chat.id,
            title: chat.title,
            avatarSeed: user.id,
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _opening = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pilih kontak')), // warna dari tema (main.dart)
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                onChanged: _onSearch,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Cari nama, email, atau NIM',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  isDense: true,
                ),
              ),
            ),
            if (_opening) const LinearProgressIndicator(),
            ListTile(
              leading: CircleAvatar(
                radius: 22,
                backgroundColor: ChatColors.primary,
                foregroundColor: Colors.white,
                child: const Icon(Icons.group_add),
              ),
              title: const Text(
                'Buat grup baru',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text('Chat bersama beberapa teman & dosen'),
              onTap: () {
                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(builder: (_) => const CreateGroupScreen()),
                );
              },
            ),
            const Divider(height: 1),
            Expanded(
              child: FutureBuilder<List<ChatUser>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.cloud_off,
                              size: 56,
                              color: Colors.grey,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              snapshot.error.toString(),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton(
                              onPressed: _retry,
                              child: const Text('Coba lagi'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final users = snapshot.data!;
                  if (users.isEmpty) {
                    return const Center(child: Text('Kontak tidak ditemukan'));
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.only(bottom: 16),
                    itemCount: users.length,
                    itemBuilder: (_, i) {
                      final u = users[i];
                      final info = [u.nim, u.prodi]
                          .whereType<String>()
                          .where((s) => s.trim().isNotEmpty)
                          .join(' • ');
                      final subtitleText = info.isNotEmpty
                          ? info
                          : (u.displayName != u.email ? u.email : null);
                      return ListTile(
                        leading: ChatAvatar(name: u.displayName, seed: u.id),
                        title: Text(u.displayName),
                        subtitle:
                            subtitleText == null ? null : Text(subtitleText),
                        trailing: u.role == 'mahasiswa'
                            ? null
                            : Chip(
                                label: Text(_formatRole(u.role)),
                                visualDensity: VisualDensity.compact,
                              ),
                        onTap: () => _start(u),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
