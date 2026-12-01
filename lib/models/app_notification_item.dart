/// Kategori notifikasi medis & layanan pasien RS PKU Gamping
enum NotificationCategory {
  antrean,
  lab,
  farmasi,
  jadwal,
  info,
}

/// Model item notifikasi pasien
class AppNotificationItem {
  final String id;
  final String title;
  final String message;
  final String time;
  final NotificationCategory category;
  final String? route;
  final dynamic routeArguments;
  bool isRead;

  AppNotificationItem({
    required this.id,
    required this.title,
    required this.message,
    required this.time,
    required this.category,
    this.route,
    this.routeArguments,
    this.isRead = false,
  });

  factory AppNotificationItem.fromJson(Map<String, dynamic> json) {
    final rawCategory = (json['category'] ?? 'antrean').toString().toLowerCase().trim();
    final category = switch (rawCategory) {
      'jadwal' => NotificationCategory.jadwal,
      'lab' => NotificationCategory.lab,
      'farmasi' => NotificationCategory.farmasi,
      'info' => NotificationCategory.info,
      _ => NotificationCategory.antrean,
    };

    return AppNotificationItem(
      id: (json['id'] ?? json['fn_id'] ?? '').toString(),
      title: (json['title'] ?? json['fs_title'] ?? '').toString(),
      message: (json['message'] ?? json['fs_body'] ?? '').toString(),
      time: _formatCreatedAt((json['created_at'] ?? json['fd_created_at'] ?? json['time'])?.toString()),
      category: category,
      route: (json['route'] ?? json['fs_route'])?.toString(),
      isRead: json['is_read'] == true || json['is_read'] == 1 || json['fb_is_read'] == 1,
    );
  }

  static String _formatCreatedAt(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 'Baru saja';
    final parsed = DateTime.tryParse(raw.trim().replaceFirst(' ', 'T'));
    if (parsed == null) return raw.trim();

    final diff = DateTime.now().difference(parsed);
    if (diff.inSeconds < 60 && !diff.isNegative) return 'Baru saja';
    if (diff.inMinutes < 60 && !diff.isNegative) return '${diff.inMinutes} menit yang lalu';
    if (diff.inHours < 24 && !diff.isNegative) return '${diff.inHours} jam yang lalu';

    const months = [
      '',
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    final hh = parsed.hour.toString().padLeft(2, '0');
    final mm = parsed.minute.toString().padLeft(2, '0');
    final dd = parsed.day.toString().padLeft(2, '0');
    final mon = (parsed.month >= 1 && parsed.month <= 12) ? months[parsed.month] : '';
    return '$dd $mon, $hh:$mm WIB';
  }

  AppNotificationItem copyWith({bool? isRead}) {
    return AppNotificationItem(
      id: id,
      title: title,
      message: message,
      time: time,
      category: category,
      route: route,
      routeArguments: routeArguments,
      isRead: isRead ?? this.isRead,
    );
  }
}
