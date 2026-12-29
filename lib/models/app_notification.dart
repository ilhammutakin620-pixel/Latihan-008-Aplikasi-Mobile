/// Model notifikasi kotak masuk dari endpoint GET /api/me/notifications.
class AppNotification {
  final int id;
  final String title;
  final String body;
  final String? imageUrl;
  final Map<String, dynamic> data;
  final String targetType;
  final DateTime createdAt;
  final bool isRead;
  final DateTime? readAt;

  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    this.imageUrl,
    this.data = const {},
    this.targetType = 'user',
    required this.createdAt,
    required this.isRead,
    this.readAt,
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    final rawData = json['data'];
    final parsedData = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : <String, dynamic>{};

    return AppNotification(
      id: (json['id'] as num).toInt(),
      title: json['title']?.toString() ?? '-',
      body: json['body']?.toString() ?? '-',
      imageUrl: json['image_url']?.toString(),
      data: parsedData,
      targetType: json['target_type']?.toString() ?? 'user',
      createdAt: DateTime.parse(json['created_at'].toString()),
      isRead: json['is_read'] == true || json['is_read'] == 1,
      readAt: json['read_at'] == null
          ? null
          : DateTime.tryParse(json['read_at'].toString()),
    );
  }

  /// Konversi menjadi Map payload untuk NotificationDetailScreen.
  Map<String, dynamic> toDetailMap() => {
        'title': title,
        'body': body,
        if (imageUrl != null && imageUrl!.trim().isNotEmpty)
          'image_url': imageUrl!.trim(),
        'notification_id': id.toString(),
        ...data,
      };
}

/// Hasil GET /api/me/notifications dalam bentuk terstruktur.
class NotificationPage {
  final List<AppNotification> items;
  final int unreadCount;

  const NotificationPage({
    required this.items,
    required this.unreadCount,
  });
}
