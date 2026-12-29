import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:login_firebase/models/chat.dart';
import 'package:login_firebase/notification_service.dart';
import 'package:login_firebase/services/api_service.dart';
import 'package:login_firebase/utils/chat_format.dart';
import 'package:login_firebase/widgets/chat_background.dart';
import 'package:login_firebase/widgets/chat_widgets.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// [Materi 10] Ruang chat (private & grup) dengan WebSocket + FCM fallback.
class ChatRoomScreen extends StatefulWidget {
  final int chatId;
  final String title;
  final String chatType;
  final int avatarSeed;

  const ChatRoomScreen({
    super.key,
    required this.chatId,
    required this.title,
    this.chatType = 'private',
    this.avatarSeed = 0,
  });

  /// Chat yang sedang dibuka di layar. NotificationService memakai ini
  /// agar TIDAK memunculkan notifikasi untuk chat yang sedang dilihat.
  static int? activeChatId;

  @override
  State<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends State<ChatRoomScreen>
    with WidgetsBindingObserver {
  static const _fallbackPollInterval = Duration(seconds: 10);
  static const _wsReconnectInterval = Duration(seconds: 3);
  static const _typingHideDuration = Duration(seconds: 3);
  static const _typingDebounceDuration = Duration(milliseconds: 400);
  static const _typingThrottleDuration = Duration(seconds: 2);

  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _random = Random();
  final _picker = ImagePicker();

  /// Urut dari yang LAMA ke yang BARU
  final List<ChatMessage> _messages = [];
  int _deliveredUpTo = 0;
  int _readUpTo = 0;
  bool _hasMore = false;

  late String _chatType;
  ChatUser? _peer;
  List<ChatUser> _members = const [];
  bool _peerTyping = false;
  String? _typingSenderName;

  bool _loading = true;
  String? _error;
  bool _fetching = false;
  bool _loadingOlder = false;
  bool _uploadingImage = false;
  bool _wsConnected = false;

  WebSocketChannel? _wsChannel;
  StreamSubscription? _wsSub;
  Timer? _wsReconnectTimer;
  Timer? _fallbackPollTimer;
  Timer? _typingHideTimer;
  Timer? _typingDebounce;
  DateTime? _lastTypingSent;
  StreamSubscription? _pushSub;

  bool get _isGroup => _chatType == 'group';

  @override
  void initState() {
    super.initState();
    _chatType = widget.chatType;
    ChatRoomScreen.activeChatId = widget.chatId;
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_onScroll);
    _pushSub = NotificationService.onForegroundMessage.listen((message) {
      final data = message.data;
      if (data['chat_id'] != '${widget.chatId}') return;
      final type = data['type'];
      if (type == 'typing') {
        _showPeerTyping(senderName: data['sender_name']?.toString());
      } else if (type == 'chat_deleted') {
        final msgId = int.tryParse('${data['message_id']}');
        if (msgId != null) _applyDeletedIds([msgId]);
      } else {
        if (type == 'chat') _clearPeerTyping();
        // Saat WebSocket aktif, pesan & status baca sudah masuk real-time
        if (!_wsConnected) _fetchNew();
      }
    });
    _loadInitial();
  }

  @override
  void dispose() {
    if (ChatRoomScreen.activeChatId == widget.chatId) {
      ChatRoomScreen.activeChatId = null;
    }
    WidgetsBinding.instance.removeObserver(this);
    _disconnectWebSocket();
    _fallbackPollTimer?.cancel();
    _typingHideTimer?.cancel();
    _typingDebounce?.cancel();
    _pushSub?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Putuskan WebSocket saat aplikasi ke background, sambung lagi saat dibuka.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ChatRoomScreen.activeChatId = widget.chatId;
      _fetchNew();
      _connectWebSocket();
    } else if (state == AppLifecycleState.paused) {
      ChatRoomScreen.activeChatId = null;
      _disconnectWebSocket();
      _fallbackPollTimer?.cancel();
      _typingDebounce?.cancel();
      _clearPeerTyping();
    }
  }

  Future<void> _connectWebSocket() async {
    _wsReconnectTimer?.cancel();
    await _wsSub?.cancel();
    _wsSub = null;
    try {
      await _wsChannel?.sink.close();
    } catch (_) {}
    _wsChannel = null;

    if (!mounted) return;
    try {
      final channel = await ApiService.connectChatSocket(widget.chatId);
      if (!mounted) {
        await channel.sink.close();
        return;
      }
      _wsChannel = channel;
      _wsSub = channel.stream.listen(
        _onWsEvent,
        onError: (_) => _onWsDisconnected(),
        onDone: _onWsDisconnected,
      );
    } catch (e) {
      debugPrint('[WS] Gagal terhubung: $e');
      _onWsDisconnected();
    }
  }

  void _disconnectWebSocket() {
    _wsReconnectTimer?.cancel();
    _wsSub?.cancel();
    _wsSub = null;
    try {
      _wsChannel?.sink.close();
    } catch (_) {}
    _wsChannel = null;
    _wsConnected = false;
  }

  void _onWsDisconnected() {
    if (!mounted) return;
    _wsConnected = false;
    _wsChannel = null;
    _wsSub = null;
    // Fallback polling aktif hanya ketika WebSocket sedang terputus
    _fallbackPollTimer ??= Timer.periodic(
      _fallbackPollInterval,
      (_) => _fetchNew(),
    );
    _wsReconnectTimer?.cancel();
    _wsReconnectTimer = Timer(_wsReconnectInterval, () {
      if (mounted && ChatRoomScreen.activeChatId == widget.chatId) {
        _connectWebSocket();
      }
    });
  }

  void _onWsEvent(dynamic raw) {
    if (!mounted || raw is! String) return;
    Map<String, dynamic> event;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      event = decoded;
    } catch (_) {
      return;
    }

    final type = event['type']?.toString();
    if (type == 'connected') {
      final wasDisconnected = !_wsConnected;
      _wsConnected = true;
      _fallbackPollTimer?.cancel();
      _fallbackPollTimer = null;
      if (wasDisconnected) _fetchNew();
      return;
    }
    if (type == 'ping') {
      try {
        _wsChannel?.sink.add(jsonEncode({'type': 'ping'}));
      } catch (_) {}
      return;
    }
    if (type == 'message' && event['message'] is Map) {
      final msg = ChatMessage.fromJson(
        Map<String, dynamic>.from(event['message'] as Map),
      );
      var isIncoming = false;
      setState(() {
        if (_mergeFromServer(msg) && !msg.isMine) isIncoming = true;
      });
      if (isIncoming) {
        _clearPeerTyping();
        _markRead();
      }
      return;
    }
    if (type == 'read') {
      final delivered = (event['delivered_up_to'] as num?)?.toInt();
      final readId = (event['read_up_to'] as num?)?.toInt();
      setState(() {
        if (delivered != null && delivered > _deliveredUpTo) {
          _deliveredUpTo = delivered;
        }
        if (readId != null && readId > _readUpTo) {
          _readUpTo = readId;
        }
      });
      return;
    }
    if (type == 'deleted') {
      final msgId = (event['message_id'] as num?)?.toInt();
      if (msgId != null) _applyDeletedIds([msgId]);
      return;
    }
    if (type == 'typing') {
      _showPeerTyping(senderName: event['sender_name']?.toString());
    }
  }

  // ------------------------------------------------------------------ DATA

  /// Pertama kali dibuka: ambil 30 pesan terbaru.
  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _waitForLogin();
      final page = await ApiService.getMessages(widget.chatId);
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(page.messages);
        _deliveredUpTo = page.deliveredUpTo;
        _readUpTo = page.readUpTo;
        _hasMore = page.hasMore;
        _peer = page.peer ?? _peer;
        _chatType = page.chatType;
        if (page.members.isNotEmpty) _members = page.members;
        _loading = false;
      });
      _markRead();
      if (page.peerTyping) _showPeerTyping();
      _connectWebSocket();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  /// Dibuka dari notifikasi saat aplikasi MATI → sesi login mungkin belum siap.
  Future<void> _waitForLogin() async {
    if (FirebaseAuth.instance.currentUser != null) return;
    await FirebaseAuth.instance
        .authStateChanges()
        .firstWhere((user) => user != null)
        .timeout(const Duration(seconds: 5), onTimeout: () => null);
  }

  /// ID pesan terakhir yang sudah ada di server (pesan "sedang dikirim" belum punya id).
  int get _lastServerId {
    for (final m in _messages.reversed) {
      if (m.id != null) return m.id!;
    }
    return 0;
  }

  /// Ambil pesan BARU saja (setelah id terakhir) + perbarui status centang.
  Future<void> _fetchNew() async {
    if (_fetching || _loading || !mounted) return;
    _fetching = true;
    try {
      final page = await ApiService.getMessages(
        widget.chatId,
        afterId: _lastServerId,
      );
      if (!mounted) return;
      var adaPesanMasuk = false;
      setState(() {
        for (final m in page.messages) {
          if (_mergeFromServer(m) && !m.isMine) adaPesanMasuk = true;
        }
        _markDeletedLocally(page.deletedIds);
        _deliveredUpTo = page.deliveredUpTo;
        _readUpTo = page.readUpTo;
        _peer = page.peer ?? _peer;
        _chatType = page.chatType;
        if (page.members.isNotEmpty) _members = page.members;
      });
      if (adaPesanMasuk) {
        _clearPeerTyping();
        _markRead();
      } else if (page.peerTyping) {
        _showPeerTyping();
      }
    } on ApiException catch (e) {
      debugPrint('[CHAT] Gagal mengambil pesan baru: $e');
    } finally {
      _fetching = false;
    }
  }

  void _markDeletedLocally(List<int> deletedIds) {
    if (deletedIds.isEmpty) return;
    final idSet = deletedIds.toSet();
    for (var i = 0; i < _messages.length; i++) {
      final m = _messages[i];
      if (m.id != null && idSet.contains(m.id) && !m.isDeleted) {
        _messages[i] = m.copyWith(
          body: ChatMessage.deletedText,
          clearImage: true,
          deletedAt: DateTime.now(),
        );
      }
    }
  }

  void _applyDeletedIds(List<int> deletedIds) {
    if (!mounted || deletedIds.isEmpty) return;
    setState(() => _markDeletedLocally(deletedIds));
  }

  void _showPeerTyping({String? senderName}) {
    if (!mounted) return;
    _typingHideTimer?.cancel();
    final trimmed = senderName?.trim();
    setState(() {
      _peerTyping = true;
      if (trimmed != null && trimmed.isNotEmpty) {
        _typingSenderName = trimmed;
      }
    });
    _typingHideTimer = Timer(_typingHideDuration, () {
      if (mounted && _peerTyping) {
        setState(() {
          _peerTyping = false;
          _typingSenderName = null;
        });
      }
    });
  }

  void _clearPeerTyping() {
    _typingHideTimer?.cancel();
    if (mounted && _peerTyping) {
      setState(() {
        _peerTyping = false;
        _typingSenderName = null;
      });
    }
  }

  void _onInputChanged(String text) {
    if (text.trim().isEmpty) {
      _typingDebounce?.cancel();
      return;
    }
    _typingDebounce?.cancel();
    _typingDebounce = Timer(_typingDebounceDuration, _sendTyping);
  }

  Future<void> _sendTyping() async {
    if (!mounted || _loading || _input.text.trim().isEmpty) return;
    final now = DateTime.now();
    if (_lastTypingSent != null &&
        now.difference(_lastTypingSent!) < _typingThrottleDuration) {
      return;
    }
    _lastTypingSent = now;
    if (_wsConnected && _wsChannel != null) {
      try {
        _wsChannel!.sink.add(jsonEncode({'type': 'typing'}));
        return;
      } catch (_) {}
    }
    try {
      await ApiService.sendTyping(widget.chatId);
    } on ApiException catch (e) {
      debugPrint('[CHAT] Gagal mengirim status mengetik: $e');
    } catch (e) {
      debugPrint('[CHAT] Gagal mengirim status mengetik: $e');
    }
  }

  /// Masukkan pesan dari server ke daftar. Jika pesan itu adalah pesan kita
  /// yang masih "sedang dikirim" (client_id sama), GANTI — jangan dobel.
  /// Mengembalikan true jika pesan benar-benar baru.
  bool _mergeFromServer(ChatMessage m) {
    if (_messages.any((x) => x.id == m.id)) return false;
    final i = _messages.indexWhere(
      (x) => x.id == null && x.clientId != null && x.clientId == m.clientId,
    );
    if (i >= 0) {
      _messages[i] = m;
      return false;
    }
    _messages.add(m);
    return true;
  }

  /// Scroll ke atas → muat pesan yang lebih lama.
  void _onScroll() {
    // ListView dibalik (reverse), jadi "atas" = maxScrollExtent
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 200) {
      _loadOlder();
    }
  }

  Future<void> _loadOlder() async {
    if (!_hasMore ||
        _loadingOlder ||
        _messages.isEmpty ||
        _messages.first.id == null) {
      return;
    }
    setState(() => _loadingOlder = true);
    try {
      final page = await ApiService.getMessages(
        widget.chatId,
        beforeId: _messages.first.id,
      );
      if (!mounted) return;
      setState(() {
        _messages.insertAll(0, page.messages);
        _hasMore = page.hasMore;
      });
    } on ApiException catch (e) {
      debugPrint('[CHAT] Gagal memuat pesan lama: $e');
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _markRead() async {
    try {
      await ApiService.markChatRead(widget.chatId);
    } on ApiException catch (e) {
      debugPrint('[CHAT] Gagal menandai dibaca: $e');
    }
  }

  // ----------------------------------------------------------------- KIRIM

  String _newClientId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 32)}';

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _typingDebounce?.cancel();
    _input.clear();

    // Tampilkan dulu secara optimistic (status jam) sebelum server menjawab
    final pending = ChatMessage.pending(
      conversationId: widget.chatId,
      body: text,
      clientId: _newClientId(),
    );
    setState(() => _messages.add(pending));
    _scrollToBottom();
    await _deliver(pending);
  }

  void _markSendFailed(ChatMessage pending) {
    if (!mounted) return;
    setState(() {
      final i = _messages.indexWhere(
        (m) => m.clientId == pending.clientId && m.id == null,
      );
      if (i >= 0) {
        _messages[i] = pending.copyWith(localStatus: MessageStatus.failed);
      }
    });
  }

  /// Kirim ke server. Berhasil -> ganti versi server. Gagal -> status gagal.
  Future<void> _deliver(ChatMessage pending) async {
    try {
      final saved = await ApiService.sendMessage(
        widget.chatId,
        pending.body,
        pending.clientId!,
      );
      if (!mounted) return;
      setState(() {
        final i = _messages.indexWhere(
          (m) => m.clientId == pending.clientId && m.id == null,
        );
        if (i >= 0) {
          _messages[i] = saved;
        } else {
          _mergeFromServer(saved); // sudah keburu masuk lewat polling
        }
      });
    } on ApiException catch (e) {
      debugPrint('[CHAT] Gagal mengirim: $e');
      _markSendFailed(pending);
    } catch (e) {
      debugPrint('[CHAT] Gagal mengirim: $e');
      _markSendFailed(pending);
    }
  }

  Future<void> _confirmDelete(ChatMessage m) async {
    if (m.id == null || !m.canDelete()) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus pesan?'),
        content: const Text(
          'Isi pesan ini akan diganti menjadi "Pesan ini telah dihapus" untuk semua anggota chat.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFB91C1C),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final updated = await ApiService.deleteMessage(widget.chatId, m.id!);
      if (!mounted) return;
      setState(() {
        final i = _messages.indexWhere((x) => x.id == updated.id);
        if (i >= 0) _messages[i] = updated;
      });
    } on ApiException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('Gagal menghapus pesan: $e');
    }
  }

  Future<void> _pickAndSendImage() async {
    if (_uploadingImage) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Pilih dari Galeri'),
              onTap: () => Navigator.pop(sheetCtx, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Ambil Foto dengan Kamera'),
              onTap: () => Navigator.pop(sheetCtx, ImageSource.camera),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;

    XFile? picked;
    try {
      picked = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 85,
      );
    } catch (e) {
      _snack('Gagal membuka gambar: $e');
      return;
    }
    if (picked == null || !mounted) return;

    final captionCtrl = TextEditingController();
    final send = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Kirim gambar'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: Image.file(File(picked!.path), fit: BoxFit.contain),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: captionCtrl,
                maxLines: 3,
                minLines: 1,
                maxLength: 2000,
                decoration: const InputDecoration(
                  hintText: 'Tambah keterangan (opsional)',
                  border: OutlineInputBorder(),
                  isDense: true,
                  counterText: '',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Kirim'),
          ),
        ],
      ),
    );
    final caption = captionCtrl.text.trim();
    captionCtrl.dispose();
    if (send != true || !mounted) return;

    setState(() => _uploadingImage = true);
    try {
      final saved = await ApiService.sendImageMessage(
        widget.chatId,
        picked.path,
        caption: caption,
        clientId: _newClientId(),
      );
      if (!mounted) return;
      setState(() => _mergeFromServer(saved));
      _scrollToBottom();
    } on ApiException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('Gagal mengunggah gambar: $e');
    } finally {
      if (mounted) setState(() => _uploadingImage = false);
    }
  }

  /// Kirim ulang pesan gagal dengan client_id YANG SAMA → server tidak membuat dobel.
  void _retry(ChatMessage failed) {
    final again = failed.copyWith(localStatus: MessageStatus.sending);
    setState(() {
      final i = _messages.indexOf(failed);
      if (i >= 0) _messages[i] = again;
    });
    _deliver(again);
  }

  // ---------------------------------------------------------------- KONTAK

  /// Buka aplikasi Telepon dengan nomor lawan bicara (tidak langsung menelepon).
  Future<void> _call() async {
    final phone = _peer?.phone;
    if (phone == null || phone.isEmpty) {
      _snack('Nomor HP ${widget.title} belum diisi di profilnya');
      return;
    }
    final ok = await launchUrl(Uri(scheme: 'tel', path: phone));
    if (!ok) _snack('Tidak bisa membuka aplikasi Telepon');
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Lembar info kontak atau info grup (menu ⋮ -> Info)
  void _showContact() {
    if (_isGroup) {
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
                ChatAvatar(
                  name: widget.title,
                  seed: widget.avatarSeed,
                  radius: 40,
                ),
                const SizedBox(height: 8),
                Text(
                  widget.title,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'Grup • ${_members.length} anggota',
                  style: const TextStyle(color: Colors.black54),
                ),
                const SizedBox(height: 12),
                const Divider(height: 1),
                for (final mem in _members)
                  ListTile(
                    leading: ChatAvatar(
                      name: mem.displayName,
                      seed: mem.id,
                      radius: 20,
                    ),
                    title: Text(mem.displayName),
                    subtitle: Text(
                      mem.prodi?.isNotEmpty == true ? mem.prodi! : mem.email,
                    ),
                    trailing: mem.isOnline
                        ? const Text(
                            'Online',
                            style: TextStyle(
                              fontSize: 12,
                              color: ChatColors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          )
                        : null,
                  ),
              ],
            ),
          ),
        ),
      );
      return;
    }

    final p = _peer;
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ChatAvatar(name: widget.title, seed: widget.avatarSeed, radius: 40),
            const SizedBox(height: 8),
            Text(
              widget.title,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            if (_statusText != null)
              Text(_statusText!, style: const TextStyle(color: Colors.black54)),
            const SizedBox(height: 8),
            if (p != null) ...[
              ListTile(
                leading: const Icon(Icons.email_outlined),
                title: Text(p.email),
              ),
              if (p.nim != null)
                ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: Text(p.nim!),
                ),
              if (p.prodi != null)
                ListTile(
                  leading: const Icon(Icons.school_outlined),
                  title: Text(p.prodi!),
                ),
              ListTile(
                leading: const Icon(Icons.phone_outlined),
                title: Text(p.phone ?? 'Nomor HP belum diisi'),
                onTap: p.phone == null ? null : _call,
              ),
            ],
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// "Online" / "terakhir dilihat ..." / null (atau jumlah anggota untuk grup)
  String? get _statusText {
    if (_isGroup) {
      return _members.isEmpty ? 'Grup' : '${_members.length} anggota';
    }
    return _peer == null
        ? null
        : formatStatusOnline(
            isOnline: _peer!.isOnline,
            lastSeenAt: _peer!.lastSeenAt,
          );
  }

  String? get _typingText {
    if (!_peerTyping) return null;
    if (_isGroup && _typingSenderName != null) {
      return '$_typingSenderName sedang mengetik...';
    }
    return 'sedang mengetik...';
  }

  void _scrollToBottom() {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  // -------------------------------------------------------------- TAMPILAN

  @override
  Widget build(BuildContext context) {
    final status = _typingText ?? _statusText;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        // Ketuk nama -> info kontak / info grup
        title: InkWell(
          onTap: _showContact,
          child: Row(
            children: [
              ChatAvatar(
                name: widget.title,
                seed: widget.avatarSeed,
                radius: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 18),
                    ),
                    if (status != null)
                      Text(
                        status,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontStyle:
                              _peerTyping ? FontStyle.italic : FontStyle.normal,
                          color: Colors.white,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (!_isGroup)
            IconButton(
              tooltip: 'Telepon',
              icon: const Icon(Icons.call),
              onPressed: _call,
            ),
          PopupMenuButton<String>(
            onSelected: (value) =>
                value == 'info' ? _showContact() : _loadInitial(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'info',
                child: Text(_isGroup ? 'Info grup' : 'Info kontak'),
              ),
              const PopupMenuItem(value: 'reload', child: Text('Muat ulang')),
            ],
          ),
        ],
      ),
      body: ChatBackground(
        child: Column(
          children: [
            if (_uploadingImage) const LinearProgressIndicator(),
            Expanded(child: _buildMessages()),
            _buildInput(),
          ],
        ),
      ),
    );
  }

  Widget _buildMessages() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: _loadInitial,
                child: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );
    }
    if (_messages.isEmpty) {
      return const Center(
        child: Text(
          'Belum ada pesan.\nKirim pesan pertama untuk memulai percakapan.',
          textAlign: TextAlign.center,
        ),
      );
    }

    // Susun baris: pemisah tanggal + gelembung, lalu dibalik
    // (ListView reverse: true -> pesan terbaru menempel di bawah, seperti WhatsApp)
    final rows = <Widget>[];
    for (var i = 0; i < _messages.length; i++) {
      final m = _messages[i];
      final hariBaru = i == 0 || !hariSama(_messages[i - 1].createdAt, m.createdAt);
      if (hariBaru) rows.add(DateChip(date: m.createdAt));
      final samePrevSender = !hariBaru &&
          _messages[i - 1].isMine == m.isMine &&
          (!_isGroup || _messages[i - 1].senderId == m.senderId);
      rows.add(
        MessageBubble(
          message: m,
          status: m.isMine
              ? m.statusWith(
                  deliveredUpTo: _deliveredUpTo,
                  readUpTo: _readUpTo,
                )
              : null,
          onRetry: () => _retry(m),
          onLongPress: m.canDelete() ? () => _confirmDelete(m) : null,
          showSenderName: _isGroup && !samePrevSender,
          // Ekor hanya di pesan pertama dari rangkaian pengirim yang sama
          showTail: !samePrevSender,
        ),
      );
    }
    if (_loadingOlder) {
      rows.insert(
        0,
        const Padding(
          padding: EdgeInsets.all(8),
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    }
    final reversed = rows.reversed.toList();

    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: reversed.length,
      itemBuilder: (_, i) => reversed[i],
    );
  }

  Widget _buildInput() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black12,
                      blurRadius: 1,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
                padding: const EdgeInsets.only(left: 16, right: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        onChanged: _onInputChanged,
                        minLines: 1,
                        maxLines: 5,
                        maxLength: 2000,
                        buildCounter: buildChatInputCounter,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          hintText: 'Ketik pesan',
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Kirim gambar',
                      onPressed: _uploadingImage ? null : _pickAndSendImage,
                      icon: const Icon(
                        Icons.photo_camera_outlined,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 48,
              height: 48,
              child: FloatingActionButton(
                heroTag: 'send',
                shape: const CircleBorder(),
                backgroundColor: ChatColors.primary,
                foregroundColor: Colors.white,
                elevation: 1,
                onPressed: _send,
                child: const Icon(Icons.send),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Counter karakter kolom pesan (Latihan A): tampil hanya saat sisa < 100.
Widget? buildChatInputCounter(
  BuildContext context, {
  required int currentLength,
  required bool isFocused,
  required int? maxLength,
}) {
  if (maxLength == null) return null;
  final remaining = maxLength - currentLength;
  if (remaining >= 100) return null;
  return Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      'Sisa $remaining karakter',
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: remaining <= 20
            ? const Color(0xFFB91C1C)
            : const Color(0xFF9A3412),
      ),
    ),
  );
}
