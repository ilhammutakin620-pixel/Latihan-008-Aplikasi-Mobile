import 'dart:async';

import 'package:flutter/material.dart';
import 'package:login_firebase/models/chat.dart';
import 'package:login_firebase/screens/chat_room_screen.dart';
import 'package:login_firebase/services/api_service.dart';
import 'package:login_firebase/widgets/chat_widgets.dart';

/// [Latihan D] Buat grup chat baru -> POST /api/me/groups
class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final _titleCtrl = TextEditingController();
  final Map<int, ChatUser> _selected = {};
  late Future<List<ChatUser>> _future;
  String _lastSearch = '';
  Timer? _debounce;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _future = ApiService.getContacts();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _titleCtrl.dispose();
    super.dispose();
  }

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

  void _toggleUser(ChatUser u) {
    setState(() {
      if (_selected.containsKey(u.id)) {
        _selected.remove(u.id);
      } else {
        _selected[u.id] = u;
      }
    });
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nama grup wajib diisi')),
      );
      return;
    }
    if (_selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih minimal satu anggota grup')),
      );
      return;
    }
    if (_submitting) return;
    setState(() => _submitting = true);

    try {
      final group = await ApiService.createGroup(
        title: title,
        userIds: _selected.keys.toList(),
      );
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ChatRoomScreen(
            chatId: group.id,
            title: group.title,
            chatType: 'group',
            avatarSeed: group.id,
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal membuat grup: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final canCreate =
        !_submitting && _titleCtrl.text.trim().isNotEmpty && _selected.isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: const Text('Buat grup baru')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              child: TextField(
                controller: _titleCtrl,
                maxLength: 100,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.group_outlined),
                  labelText: 'Nama grup',
                  hintText: 'Contoh: Kelas Mobile A',
                  filled: true,
                  fillColor: Colors.white,
                  counterText: '',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  isDense: true,
                ),
              ),
            ),
            if (_selected.isNotEmpty)
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final u in _selected.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: InputChip(
                          label: Text(u.displayName),
                          onDeleted: () => _toggleUser(u),
                        ),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: TextField(
                onChanged: _onSearch,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Cari anggota (nama, email, atau NIM)',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  isDense: true,
                ),
              ),
            ),
            if (_submitting) const LinearProgressIndicator(),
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
                    padding: const EdgeInsets.only(bottom: 84),
                    itemCount: users.length,
                    itemBuilder: (_, i) {
                      final u = users[i];
                      final checked = _selected.containsKey(u.id);
                      final info = [u.nim, u.prodi]
                          .whereType<String>()
                          .where((s) => s.trim().isNotEmpty)
                          .join(' • ');
                      final subtitleText = info.isNotEmpty
                          ? info
                          : (u.displayName != u.email ? u.email : null);
                      return CheckboxListTile(
                        value: checked,
                        onChanged: (_) => _toggleUser(u),
                        secondary: ChatAvatar(name: u.displayName, seed: u.id),
                        title: Text(u.displayName),
                        subtitle:
                            subtitleText == null ? null : Text(subtitleText),
                        controlAffinity: ListTileControlAffinity.trailing,
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: canCreate ? ChatColors.fab : Colors.grey.shade400,
        foregroundColor: Colors.white,
        onPressed: canCreate ? _submit : null,
        icon: const Icon(Icons.check),
        label: Text(
          _selected.isEmpty
              ? 'Buat Grup'
              : 'Buat Grup (${_selected.length})',
        ),
      ),
    );
  }
}
