import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:pku_gamping_app/core/network/api_client.dart';
import 'package:pku_gamping_app/core/routes/app_routes.dart';
import 'package:pku_gamping_app/core/session/session_manager.dart';
import 'package:pku_gamping_app/models/antrean_model.dart';
import 'package:pku_gamping_app/models/app_notification_item.dart';
import 'package:pku_gamping_app/services/app_feedback_service.dart';
import 'package:pku_gamping_app/widgets/feedback/app_feedback_dialog.dart';
import 'package:pku_gamping_app/widgets/notifications/notification_center_sheet.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Handler background/terminated FCM wajib berupa fungsi top-level dengan entry-point pragma.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await Firebase.initializeApp();
    }
  } catch (e) {
    debugPrint('[FCM Background] Init skipped: $e');
  }
}

/// Hasil perhitungan jadwal dan konten pengingat lokal H-1 antrean pasien.
class H1ReminderSchedule {
  const H1ReminderSchedule({
    required this.scheduledAt,
    required this.title,
    required this.body,
  });

  final tz.TZDateTime scheduledAt;
  final String title;
  final String body;
}

/// Layanan terpusat untuk mengelola push notification FCM, izin OS Android,
/// jadwal pengingat H-1, dan Pusat Notifikasi pasien dari backend.
class AppNotificationService {
  AppNotificationService._();

  static const String _channelId = 'pkug_antrean_channel';
  static const String _channelName = 'Pengingat Antrean PKU Gamping';
  static const String _channelDescription =
      'Notifikasi pendaftaran, pengingat H-1, dan giliran antrean poli.';
  static const int _h1ReminderId = 9001;

  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  static final ValueNotifier<bool> isEnabledNotifier = ValueNotifier<bool>(false);
  static final ValueNotifier<List<AppNotificationItem>> notificationsNotifier =
      ValueNotifier<List<AppNotificationItem>>([]);
  static final ValueNotifier<int> unreadCountNotifier = ValueNotifier<int>(0);

  static bool _firebaseReady = false;
  static bool _localPluginReady = false;
  static bool _tzReady = false;

  /// Hook khusus pengujian unit agar alur backend & token dapat diuji dengan mock Dio.
  @visibleForTesting
  static bool debugForceReadyForTest = false;

  /// Penyedia token FCM tiruan khusus pengujian unit.
  @visibleForTesting
  static Future<String?> Function()? debugTokenProvider;

  static String? _pendingRoute;
  static StreamSubscription<RemoteMessage>? _onMessageSub;
  static StreamSubscription<RemoteMessage>? _onOpenedSub;
  static StreamSubscription<String>? _onTokenRefreshSub;

  static bool get _isAndroidNative =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool get _hasPatientSession =>
      SessionManager.hasValidSession() && !SessionManager.isGuestMode;

  static bool get _canCallBackend =>
      _firebaseReady || _localPluginReady || debugForceReadyForTest;

  /// Inisialisasi saat aplikasi pertama kali dimuat.
  static Future<void> init() async {
    final enabled = SessionManager.isNotificationEnabled;
    isEnabledNotifier.value = enabled;
    _recalculateUnread();

    _initTimezone();
    await _initLocalNotifications();
    await _initFirebaseMessaging();

    if (enabled && _localPluginReady) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_ensureOsPermissionIfEnabled());
      });
    }

    if (_hasPatientSession) {
      if (enabled) unawaited(syncDeviceToken());
      unawaited(fetchNotifications());
    } else {
      notificationsNotifier.value = [];
      _recalculateUnread();
    }
  }

  static void _initTimezone() {
    if (_tzReady) return;
    try {
      tz_data.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));
      _tzReady = true;
    } catch (e) {
      debugPrint('[AppNotificationService] Timezone init failed: $e');
    }
  }

  static Future<void> _initLocalNotifications() async {
    if (_localPluginReady || !_isAndroidNative) return;
    try {
      const initSettings = InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_pkug'),
      );
      await _localNotifications.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (response) {
          _openFromData(_decodePayload(response.payload));
        },
      );

      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: _channelDescription,
          importance: Importance.max,
          playSound: true,
        ),
      );

      final launchDetails = await _localNotifications.getNotificationAppLaunchDetails();
      final launchPayload = launchDetails?.notificationResponse?.payload;
      if ((launchDetails?.didNotificationLaunchApp ?? false) &&
          launchPayload != null &&
          launchPayload.trim().isNotEmpty) {
        _openFromData(_decodePayload(launchPayload), markRead: false, navigate: false);
      }

      _localPluginReady = true;
    } catch (e) {
      debugPrint('[AppNotificationService] Local notifications init skipped: $e');
    }
  }

  static Future<void> _initFirebaseMessaging() async {
    if (_firebaseReady || !_isAndroidNative) return;
    try {
      await Firebase.initializeApp();
      _firebaseReady = true;

      await _onMessageSub?.cancel();
      _onMessageSub = FirebaseMessaging.onMessage.listen(_handleForegroundMessage);

      await _onOpenedSub?.cancel();
      _onOpenedSub = FirebaseMessaging.onMessageOpenedApp.listen(
        (message) => _openFromData(message.data),
      );

      await _onTokenRefreshSub?.cancel();
      _onTokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
        if (isEnabledNotifier.value && _hasPatientSession) {
          unawaited(_uploadTokenToBackend(newToken));
        }
      });

      final initialMsg = await FirebaseMessaging.instance.getInitialMessage();
      if (initialMsg != null) {
        _openFromData(initialMsg.data, markRead: false, navigate: false);
      }
    } catch (e) {
      debugPrint('[AppNotificationService] Firebase init skipped: $e');
    }
  }

  static Future<void> _handleForegroundMessage(RemoteMessage message) async {
    final title = message.notification?.title ?? message.data['title']?.toString() ?? 'Info Antrean';
    final body = message.notification?.body ?? message.data['body']?.toString() ?? '';

    if (isEnabledNotifier.value && _localPluginReady && body.isNotEmpty) {
      await _localNotifications.show(
        id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
        title: title,
        body: body,
        notificationDetails: _buildAndroidDetails(),
        payload: jsonEncode({
          'route': _resolveRoute(message.data['route']),
          'notif_id': message.data['notif_id']?.toString() ?? '',
        }),
      );
    }

    await fetchNotifications();
  }

  static NotificationDetails _buildAndroidDetails() {
    return const NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        color: Color(0xFF004AAD),
        icon: 'ic_stat_pkug',
        largeIcon: DrawableResourceAndroidBitmap('pkug_notification_logo'),
      ),
    );
  }

  static Map<String, dynamic> _decodePayload(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const {};
    try {
      final parsed = jsonDecode(raw);
      return parsed is Map ? Map<String, dynamic>.from(parsed) : const {};
    } catch (_) {
      return const {};
    }
  }

  static String _resolveRoute(dynamic rawRoute) {
    final route = rawRoute?.toString().trim() ?? '';
    return route.isNotEmpty ? route : AppRoutes.queueDetail;
  }

  static void _openFromData(
    Map<String, dynamic> data, {
    bool markRead = true,
    bool navigate = true,
  }) {
    if (markRead) {
      final notifId = data['notif_id']?.toString() ?? '';
      if (notifId.isNotEmpty) markAsRead(notifId);
    }
    final route = _resolveRoute(data['route']);
    if (!navigate) {
      _pendingRoute = route;
      return;
    }
    final nav = AppFeedback.navigatorKey.currentState;
    if (nav == null) {
      _pendingRoute = route;
    } else {
      nav.pushNamed(route);
    }
  }

  /// Mengambil dan menghapus rute tertunda dari tap notifikasi saat cold start.
  static String? consumePendingRoute() {
    final route = _pendingRoute;
    _pendingRoute = null;
    return route;
  }

  static Future<void> _ensureOsPermissionIfEnabled() async {
    if (!isEnabledNotifier.value || !_isAndroidNative || !_localPluginReady) return;
    try {
      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final osEnabled = await androidPlugin?.areNotificationsEnabled() ?? true;
      if (!osEnabled) {
        await _requestOsPermission();
      }
    } catch (e) {
      debugPrint('[AppNotificationService] OS permission check skipped: $e');
    }
  }

  /// Meminta izin notifikasi Android 13+ dan FCM lalu mengembalikan true jika siap.
  static Future<void> _requestOsPermission() async {
    if (!_isAndroidNative) return;
    try {
      if (_localPluginReady) {
        final androidPlugin = _localNotifications
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        await androidPlugin?.requestNotificationsPermission();
      }
      if (_firebaseReady) {
        await FirebaseMessaging.instance.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
      }
    } catch (e) {
      debugPrint('[AppNotificationService] Permission request warning: $e');
    }
  }

  /// Mengambil token FCM perangkat dan mengirimnya ke `POST /user/fcm-token`.
  static Future<void> syncDeviceToken() async {
    if ((!_firebaseReady && !debugForceReadyForTest) ||
        !_isAndroidNative ||
        !isEnabledNotifier.value ||
        !_hasPatientSession) {
      return;
    }
    try {
      final token = debugTokenProvider != null
          ? await debugTokenProvider!()
          : await FirebaseMessaging.instance.getToken();
      if (token != null && token.trim().isNotEmpty) {
        await _uploadTokenToBackend(token.trim());
      }
    } catch (e) {
      debugPrint('[AppNotificationService] Gagal ambil/kirim FCM token: $e');
    }
  }

  static Future<void> _uploadTokenToBackend(String fcmToken) async {
    try {
      await ApiClient.dio.post(
        '/user/fcm-token',
        data: {'fcm_token': fcmToken, 'device_type': 'android'},
      );
      debugPrint('[AppNotificationService] FCM token terdaftar ke backend.');
    } catch (e) {
      debugPrint('[AppNotificationService] Gagal upload FCM token: $e');
    }
  }

  /// Menonaktifkan token FCM perangkat di backend (`POST /user/fcm-token/revoke`).
  static Future<void> revokeDeviceToken() async {
    if ((!_firebaseReady && !debugForceReadyForTest) ||
        !_isAndroidNative ||
        !SessionManager.hasValidSession()) {
      return;
    }
    try {
      await ApiClient.dio.post(
        '/user/fcm-token/revoke',
        data: {'device_type': 'android'},
      );
    } catch (e) {
      debugPrint('[AppNotificationService] Gagal revoke FCM token: $e');
    }
  }

  /// Menarik daftar notifikasi asli pasien dari `GET /notifikasi`.
  static Future<void> fetchNotifications() async {
    if (!_hasPatientSession) {
      notificationsNotifier.value = [];
      _recalculateUnread();
      return;
    }
    if (!_canCallBackend) return;

    try {
      final response = await ApiClient.dio.get('/notifikasi');
      final body = response.data;
      if (body is Map<String, dynamic> && body['status'] == true) {
        final rawList = body['data'];
        if (rawList is List) {
          notificationsNotifier.value = rawList
              .whereType<Map>()
              .map((item) => AppNotificationItem.fromJson(Map<String, dynamic>.from(item)))
              .toList();
          _recalculateUnread();
        }
      }
    } catch (e) {
      debugPrint('[AppNotificationService] Gagal fetch /notifikasi: $e');
    }
  }

  /// Menghitung target waktu pengingat lokal H-1 (`19:00 WIB`) atau fallback
  /// pagi hari kunjungan (`06:30 WIB`). Mengembalikan `null` jika sudah lewat.
  static H1ReminderSchedule? buildH1ReminderSchedule(
    AntreanAktifModel antrean, {
    tz.TZDateTime? now,
  }) {
    if (antrean.rawTanggal.trim().isEmpty) return null;

    final visitDate = DateTime.tryParse(antrean.rawTanggal.trim());
    if (visitDate == null) return null;

    _initTimezone();
    if (!_tzReady) return null;

    final h1At19 = tz.TZDateTime(
      tz.local,
      visitDate.year,
      visitDate.month,
      visitDate.day,
      19,
      0,
    ).subtract(const Duration(days: 1));

    final currentNow = now ?? tz.TZDateTime.now(tz.local);
    tz.TZDateTime? target = h1At19;
    String title = 'Pengingat Antrean Besok';
    String body =
        'Besok giliran periksa kamu: Antrean no. ${antrean.nomorAntrean} di ${antrean.poli} (${antrean.dokter}) pukul ${antrean.jam}.';

    // Jika mendaftar pada malam H-1 setelah pukul 19:00 untuk jadwal besok,
    // jadwalkan pengingat di pagi hari pemeriksaan pukul 06:30 WIB.
    if (!target.isAfter(currentNow)) {
      final morningOfVisit = tz.TZDateTime(
        tz.local,
        visitDate.year,
        visitDate.month,
        visitDate.day,
        6,
        30,
      );
      if (morningOfVisit.isAfter(currentNow)) {
        target = morningOfVisit;
        title = 'Pengingat Antrean Hari Ini';
        body =
            'Hari ini jadwal periksa kamu: Antrean no. ${antrean.nomorAntrean} di ${antrean.poli} (${antrean.dokter}) pukul ${antrean.jam}.';
      } else {
        target = null;
      }
    }

    if (target == null) return null;
    return H1ReminderSchedule(
      scheduledAt: target,
      title: title,
      body: body,
    );
  }

  /// Menjadwalkan pengingat lokal OS untuk H-1 sebelum tanggal pemeriksaan (19:00 WIB).
  static Future<void> syncScheduleForActiveQueue(AntreanAktifModel? antrean) async {
    if (antrean == null || !isEnabledNotifier.value) {
      await cancelH1Reminder();
      return;
    }
    if (!_localPluginReady || !_isAndroidNative) return;

    final schedule = buildH1ReminderSchedule(antrean);
    if (schedule == null) {
      await cancelH1Reminder();
      return;
    }

    try {
      await _localNotifications.zonedSchedule(
        id: _h1ReminderId,
        title: schedule.title,
        body: schedule.body,
        scheduledDate: schedule.scheduledAt,
        notificationDetails: _buildAndroidDetails(),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: jsonEncode({'route': AppRoutes.queueDetail}),
      );
    } catch (e) {
      debugPrint('[AppNotificationService] Gagal menjadwalkan pengingat H-1: $e');
    }
  }

  /// Membatalkan alarm lokal pengingat H-1.
  static Future<void> cancelH1Reminder() async {
    if (!_localPluginReady || !_isAndroidNative) return;
    try {
      await _localNotifications.cancel(id: _h1ReminderId);
    } catch (e) {
      debugPrint('[AppNotificationService] Gagal membatalkan pengingat H-1: $e');
    }
  }

  /// Dipanggil setelah user berhasil login.
  static Future<void> onUserAuthenticated() async {
    if (isEnabledNotifier.value) {
      await _ensureOsPermissionIfEnabled();
      await syncDeviceToken();
    }
    await fetchNotifications();
  }

  /// Dipanggil sebelum session dibersihkan saat user logout.
  static Future<void> onUserLoggedOut() async {
    await revokeDeviceToken();
    await cancelH1Reminder();
    notificationsNotifier.value = [];
    _recalculateUnread();
  }

  /// Dipanggil setelah pasien sukses mendaftar antrean (`POST /booking/simpan`).
  static Future<void> onBookingCreated(AntreanAktifModel antrean) async {
    await syncScheduleForActiveQueue(antrean);
    await fetchNotifications();
  }

  /// Dipanggil setelah pasien membatalkan antrean (`POST /booking/batal`).
  static Future<void> onBookingCancelled() async {
    await cancelH1Reminder();
    await fetchNotifications();
  }

  /// Hitung ulang jumlah notifikasi yang belum dibaca.
  static void _recalculateUnread() {
    if (!isEnabledNotifier.value) {
      unreadCountNotifier.value = 0;
      return;
    }
    unreadCountNotifier.value =
        notificationsNotifier.value.where((n) => !n.isRead).length;
  }

  /// Menangani aksi saat ikon lonceng ditekan.
  static void handleBellTap(BuildContext context) {
    if (!isEnabledNotifier.value) {
      showPermissionDialog(context);
    } else {
      showNotificationCenter(context);
    }
  }

  /// Tampilkan Dialog Permintaan Izin Edukatif (Sebelum Aktif).
  static Future<bool?> showPermissionDialog(BuildContext context) async {
    return showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) => AppFeedbackDialog(
        type: FeedbackDialogType.notificationPermission,
        title: 'Aktifkan Notifikasi',
        message:
            'Dapatkan pengingat H-1 dan pemberitahuan giliran antrean poli langsung ke perangkat Anda.',
        confirmText: 'Aktifkan Notifikasi',
        cancelText: 'Nanti saja',
        onConfirm: () async {
          await enableNotifications(context);
        },
      ),
    );
  }

  /// Aktifkan notifikasi perangkat + daftarkan token FCM.
  static Future<void> enableNotifications(BuildContext context) async {
    await _requestOsPermission();
    await SessionManager.setNotificationEnabled(true);
    isEnabledNotifier.value = true;
    _recalculateUnread();

    await syncDeviceToken();
    await fetchNotifications();

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Row(
            children: [
              Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Notifikasi antrean aktif! Pengingat akan dikirim ke perangkat Anda.',
                ),
              ),
            ],
          ),
          backgroundColor: Color(0xFF16A34A),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 3),
        ),
      );
    }
  }

  /// Nonaktifkan notifikasi perangkat + cabut token FCM.
  static Future<void> disableNotifications(BuildContext context) async {
    await revokeDeviceToken();
    await cancelH1Reminder();
    await SessionManager.setNotificationEnabled(false);
    isEnabledNotifier.value = false;
    _recalculateUnread();

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Notifikasi dinonaktifkan'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  /// Toggle on/off.
  static Future<void> toggleNotifications(BuildContext context, bool value) =>
      value ? enableNotifications(context) : disableNotifications(context);

  static Future<void> _syncReadStatusToBackend(Map<String, dynamic> payload) async {
    if (!_canCallBackend || !_hasPatientSession) return;
    try {
      await ApiClient.dio.post('/notifikasi/read', data: payload);
    } catch (_) {}
  }

  /// Tandai satu notifikasi sebagai telah dibaca.
  static void markAsRead(String id) {
    final list = List<AppNotificationItem>.from(notificationsNotifier.value);
    final idx = list.indexWhere((n) => n.id == id);
    if (idx != -1 && !list[idx].isRead) {
      list[idx] = list[idx].copyWith(isRead: true);
      notificationsNotifier.value = list;
      _recalculateUnread();
    }

    if (id.isNotEmpty) {
      unawaited(_syncReadStatusToBackend({'id': id}));
    }
  }

  /// Tandai semua notifikasi sebagai telah dibaca.
  static void markAllAsRead() {
    final list = notificationsNotifier.value
        .map((n) => n.copyWith(isRead: true))
        .toList();
    notificationsNotifier.value = list;
    _recalculateUnread();

    unawaited(_syncReadStatusToBackend({'all': true}));
  }

  /// Buka Pusat Notifikasi (Setelah Aktif).
  static void showNotificationCenter(BuildContext context) {
    unawaited(fetchNotifications());
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const NotificationCenterSheet(),
    );
  }
}
