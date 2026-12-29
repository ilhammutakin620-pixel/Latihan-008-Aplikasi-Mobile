/// [Materi 10] Model untuk fitur chat.
///
/// Status pesan milik kita (seperti WhatsApp):
///   sending    ⏱  sedang dikirim (belum sampai server)
///   failed     ⚠  gagal dikirim (ketuk untuk kirim ulang)
///   sent       ✓  tersimpan di server
///   delivered  ✓✓ sudah sampai di HP penerima
///   read       ✓✓ (biru) sudah dibaca penerima
enum MessageStatus { sending, failed, sent, delivered, read }

/// User yang bisa diajak chat (dari GET /api/me/contacts).
class ChatUser {
  final int id;
  final String? name;
  final String email;
  final String? nim;
  final String? prodi;
  final String role;
  final String? photoUrl;

  /// Nomor HP — hanya dikirim untuk lawan bicara (tombol telepon)
  final String? phone;

  /// Terakhir aktif memakai aplikasi (dicatat backend)
  final DateTime? lastSeenAt;

  /// Aktif dalam 60 detik terakhir — dihitung SERVER (jam HP bisa berbeda)
  final bool isOnline;

  const ChatUser({
    required this.id,
    this.name,
    required this.email,
    this.nim,
    this.prodi,
    this.role = 'mahasiswa',
    this.photoUrl,
    this.phone,
    this.lastSeenAt,
    this.isOnline = false,
  });

  factory ChatUser.fromJson(Map<String, dynamic> json) => ChatUser(
        id: json['id'] as int,
        name: json['name'] as String?,
        email: json['email'] as String,
        nim: json['nim'] as String?,
        prodi: json['prodi'] as String?,
        role: json['role'] as String? ?? 'mahasiswa',
        photoUrl: json['photo_url'] as String?,
        phone: json['phone'] as String?,
        lastSeenAt: json['last_seen_at'] == null
            ? null
            : DateTime.parse(json['last_seen_at'] as String),
        isOnline: json['is_online'] as bool? ?? false,
      );

  String get displayName =>
      (name != null && name!.trim().isNotEmpty) ? name! : email;
}

/// Satu pesan.
class ChatMessage {
  static const String deletedText = 'Pesan ini telah dihapus';

  /// null jika pesan masih dikirim (belum punya id dari server)
  final int? id;
  final int conversationId;
  final int senderId;
  final String? senderName;
  final String body;
  final String? imageUrl;

  /// ID buatan aplikasi -> mencegah pesan dobel saat dikirim ulang
  final String? clientId;
  final DateTime createdAt;
  final DateTime? deletedAt;
  final bool isMine;

  /// Hanya untuk pesan yang sedang/gagal dikirim (status lain dihitung dari server)
  final MessageStatus? localStatus;

  const ChatMessage({
    this.id,
    required this.conversationId,
    required this.senderId,
    this.senderName,
    required this.body,
    this.imageUrl,
    this.clientId,
    required this.createdAt,
    this.deletedAt,
    required this.isMine,
    this.localStatus,
  });

  bool get isDeleted => deletedAt != null;

  bool get hasImage =>
      !isDeleted && imageUrl != null && imageUrl!.trim().isNotEmpty;

  String get previewText {
    if (isDeleted) return deletedText;
    if (hasImage) {
      return body.trim().isEmpty ? '[Gambar]' : '[Gambar] ${body.trim()}';
    }
    return body;
  }

  /// Pesan milik sendiri yang sudah tersimpan boleh dihapus maksimal 1 jam.
  bool canDelete({DateTime? now}) {
    if (!isMine || id == null || isDeleted) return false;
    final current = now ?? DateTime.now();
    return current.difference(createdAt) <= const Duration(hours: 1);
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final deletedAt = json['deleted_at'] == null
        ? null
        : DateTime.parse(json['deleted_at'] as String);
    return ChatMessage(
      id: json['id'] as int,
      conversationId: json['conversation_id'] as int,
      senderId: json['sender_id'] as int,
      senderName: json['sender_name'] as String?,
      body: deletedAt != null ? deletedText : (json['body'] as String? ?? ''),
      imageUrl: deletedAt != null ? null : json['image_url'] as String?,
      clientId: json['client_id'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      deletedAt: deletedAt,
      isMine: json['is_mine'] as bool? ?? false,
    );
  }

  /// Pesan sementara yang ditampilkan SEBELUM server menjawab ("optimistic UI").
  factory ChatMessage.pending({
    required int conversationId,
    required String body,
    required String clientId,
    String? imageUrl,
  }) =>
      ChatMessage(
        conversationId: conversationId,
        senderId: 0,
        body: body,
        imageUrl: imageUrl,
        clientId: clientId,
        createdAt: DateTime.now(),
        isMine: true,
        localStatus: MessageStatus.sending,
      );

  ChatMessage copyWith({
    String? body,
    String? imageUrl,
    bool clearImage = false,
    DateTime? deletedAt,
    MessageStatus? localStatus,
  }) =>
      ChatMessage(
        id: id,
        conversationId: conversationId,
        senderId: senderId,
        senderName: senderName,
        body: body ?? this.body,
        imageUrl: clearImage ? null : (imageUrl ?? this.imageUrl),
        clientId: clientId,
        createdAt: createdAt,
        deletedAt: deletedAt ?? this.deletedAt,
        isMine: isMine,
        localStatus: localStatus ?? this.localStatus,
      );

  /// Hitung status centang dari "progres" lawan bicara yang dikirim server:
  ///   deliveredUpTo = id pesan terakhir yang sudah SAMPAI di HP lawan
  ///   readUpTo      = id pesan terakhir yang sudah DIBACA lawan
  MessageStatus statusWith({required int deliveredUpTo, required int readUpTo}) {
    if (localStatus != null) return localStatus!;
    if (id == null) return MessageStatus.sending;
    if (readUpTo >= id!) return MessageStatus.read;
    if (deliveredUpTo >= id!) return MessageStatus.delivered;
    return MessageStatus.sent;
  }
}

/// Satu percakapan di daftar chat (GET /api/me/chats).
class Conversation {
  final int id;
  final String type; // "private" / "group"
  final String title;
  final ChatUser? peer; // lawan bicara (chat private)
  final int memberCount;
  final ChatMessage? lastMessage;
  final int unreadCount;
  final int deliveredUpTo;
  final int readUpTo;

  const Conversation({
    required this.id,
    required this.type,
    required this.title,
    this.peer,
    this.memberCount = 2,
    this.lastMessage,
    this.unreadCount = 0,
    this.deliveredUpTo = 0,
    this.readUpTo = 0,
  });

  bool get isGroup => type == 'group';

  factory Conversation.fromJson(Map<String, dynamic> json) => Conversation(
        id: json['id'] as int,
        type: json['type'] as String? ?? 'private',
        title: json['title'] as String? ?? 'Chat',
        peer: json['peer'] == null
            ? null
            : ChatUser.fromJson(json['peer'] as Map<String, dynamic>),
        memberCount: (json['member_count'] as num?)?.toInt() ?? 2,
        lastMessage: json['last_message'] == null
            ? null
            : ChatMessage.fromJson(json['last_message'] as Map<String, dynamic>),
        unreadCount: json['unread_count'] as int? ?? 0,
        deliveredUpTo: json['delivered_up_to'] as int? ?? 0,
        readUpTo: json['read_up_to'] as int? ?? 0,
      );

  /// Untuk kolom pencarian di daftar chat: cocok dengan nama atau isi pesan terakhir?
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return title.toLowerCase().contains(q) ||
        (lastMessage?.previewText.toLowerCase().contains(q) ?? false);
  }

  /// Status centang pesan terakhir (hanya berarti jika pesan itu milik kita).
  MessageStatus? get lastMessageStatus => lastMessage?.isMine == true
      ? lastMessage!.statusWith(deliveredUpTo: deliveredUpTo, readUpTo: readUpTo)
      : null;
}

/// Hasil GET /api/me/chats
class ChatList {
  final List<Conversation> items;
  final int totalUnread;

  const ChatList({required this.items, required this.totalUnread});
}

/// Hasil GET /api/me/chats/{id}/messages
class MessagePage {
  final List<ChatMessage> messages;
  final int deliveredUpTo;
  final int readUpTo;
  final bool hasMore; // masih ada pesan yang lebih lama?

  /// Lawan bicara (chat private): nama, HP, status online -> AppBar ruang chat
  final ChatUser? peer;
  final String chatType;
  final String? chatTitle;
  final List<ChatUser> members;
  final List<int> deletedIds;
  final bool peerTyping;

  bool get isGroup => chatType == 'group';

  const MessagePage({
    required this.messages,
    required this.deliveredUpTo,
    required this.readUpTo,
    required this.hasMore,
    this.peer,
    this.chatType = 'private',
    this.chatTitle,
    this.members = const [],
    this.deletedIds = const [],
    this.peerTyping = false,
  });
}
