import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pku_gamping_app/core/config/app_config.dart';
import 'package:pku_gamping_app/core/network/api_client.dart';
import 'package:pku_gamping_app/core/routes/app_routes.dart';
import 'package:pku_gamping_app/core/session/session_manager.dart';
import 'package:pku_gamping_app/models/antrean_model.dart';
import 'package:pku_gamping_app/models/app_notification_item.dart';
import 'package:pku_gamping_app/services/app_notification_service.dart';
import 'package:pku_gamping_app/services/simrs_service.dart';
import 'package:pku_gamping_app/widgets/notifications/home_notification_banner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class _RealHttpOverrides extends HttpOverrides {}

class _RecordedRequest {
  _RecordedRequest({
    required this.method,
    required this.path,
    required this.headers,
    required this.data,
  });

  final String method;
  final String path;
  final Map<String, dynamic> headers;
  final dynamic data;
}

class _MockHttpClientAdapter implements HttpClientAdapter {
  _MockHttpClientAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Map<String, dynamic> body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _RealHttpOverrides();
  tz_data.initializeTimeZones();

  late HttpClientAdapter originalAdapter;
  late List<_RecordedRequest> recordedRequests;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SessionManager.init();
    ApiClient.setBaseUrl(AppConfig.localhostUrl);
    originalAdapter = ApiClient.dio.httpClientAdapter;
    recordedRequests = [];

    AppNotificationService.debugForceReadyForTest = false;
    AppNotificationService.debugTokenProvider = null;
    AppNotificationService.notificationsNotifier.value = [];
    AppNotificationService.isEnabledNotifier.value = false;
    AppNotificationService.unreadCountNotifier.value = 0;
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    AppNotificationService.debugForceReadyForTest = false;
    AppNotificationService.debugTokenProvider = null;
    AppNotificationService.notificationsNotifier.value = [];
    AppNotificationService.isEnabledNotifier.value = false;
    AppNotificationService.unreadCountNotifier.value = 0;
    ApiClient.dio.httpClientAdapter = originalAdapter;
    await SessionManager.clearSession();
  });

  group('Model Parsing & State Dasar', () {
    test('mem-parse item notifikasi antrean dan jadwal dari backend', () {
      final itemAntrean = AppNotificationItem.fromJson({
        'id': '12',
        'title': 'Antrean Kamu Terdaftar',
        'message': 'Antrean kamu nomor 3 di Poli Anak.',
        'category': 'antrean',
        'route': '/queue-detail',
        'is_read': false,
        'created_at': DateTime.now().toIso8601String(),
      });
      final itemJadwal = AppNotificationItem.fromJson({
        'id': '13',
        'title': 'Pengingat Antrean Besok',
        'message': 'Besok jadwal pemeriksaan kamu.',
        'category': 'jadwal',
        'route': '/queue-detail',
        'is_read': 1,
        'created_at': '2026-12-01 19:00:00',
      });

      expect(itemAntrean.id, '12');
      expect(itemAntrean.category, NotificationCategory.antrean);
      expect(itemAntrean.isRead, isFalse);
      expect(itemAntrean.route, '/queue-detail');

      expect(itemJadwal.id, '13');
      expect(itemJadwal.category, NotificationCategory.jadwal);
      expect(itemJadwal.isRead, isTrue);
    });
  });

  group('QA-01 & QA-06: Opt-Out Awal, Banner Beranda, & Guest Mode', () {
    test(
      'QA-01: init awal menjaga isEnabledNotifier == false dan unreadCount == 0',
      () async {
        await AppNotificationService.init();

        expect(SessionManager.isNotificationEnabled, isFalse);
        expect(AppNotificationService.isEnabledNotifier.value, isFalse);
        expect(AppNotificationService.unreadCountNotifier.value, 0);
      },
    );

    testWidgets(
      'QA-01: HomeNotificationBanner tampil saat nonaktif dan hilang saat aktif',
      (tester) async {
        AppNotificationService.isEnabledNotifier.value = false;

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: HomeNotificationBanner()),
          ),
        );

        expect(find.text('Notifikasi Belum Aktif'), findsOneWidget);
        expect(find.text('Aktifkan'), findsOneWidget);

        AppNotificationService.isEnabledNotifier.value = true;
        await tester.pump();

        expect(find.text('Notifikasi Belum Aktif'), findsNothing);
      },
    );

    test(
      'QA-06: Guest Mode tidak pernah memanggil /user/fcm-token maupun /notifikasi dan mengosongkan daftar',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        AppNotificationService.debugForceReadyForTest = true;
        AppNotificationService.debugTokenProvider = () async => 'guest-fcm-token';

        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) {
          recordedRequests.add(
            _RecordedRequest(
              method: options.method,
              path: options.path,
              headers: Map<String, dynamic>.from(options.headers),
              data: options.data,
            ),
          );
          return _jsonResponse({'status': true});
        });

        AppNotificationService.notificationsNotifier.value = [
          AppNotificationItem(
            id: '99',
            title: 'Lama',
            message: 'Sisa data lama',
            time: 'Baru saja',
            category: NotificationCategory.antrean,
          ),
        ];
        await SessionManager.setNotificationEnabled(true);
        await SessionManager.setGuestMode(true);

        await AppNotificationService.init();
        await AppNotificationService.syncDeviceToken();
        await AppNotificationService.fetchNotifications();

        expect(AppNotificationService.notificationsNotifier.value, isEmpty);
        expect(AppNotificationService.unreadCountNotifier.value, 0);
        expect(
          recordedRequests.where((r) => r.path.contains('fcm-token')),
          isEmpty,
        );
        expect(
          recordedRequests.where((r) => r.path.contains('notifikasi')),
          isEmpty,
        );
      },
    );
  });

  group('QA-05: Logout Revoke Token & Bersihkan Notifikasi', () {
    test(
      'QA-05: SimrsService.logout memanggil /user/fcm-token/revoke dengan JWT aktif lalu membersihkan state & sesi',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        AppNotificationService.debugForceReadyForTest = true;

        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) {
          recordedRequests.add(
            _RecordedRequest(
              method: options.method,
              path: options.path,
              headers: Map<String, dynamic>.from(options.headers),
              data: options.data,
            ),
          );
          return _jsonResponse({'status': true, 'message': 'Revoked'});
        });

        await SessionManager.saveSession(
          token: 'jwt-active-token',
          namaPasien: 'Pasien Uji',
          fsMr: '347104100407951',
        );
        AppNotificationService.isEnabledNotifier.value = true;
        AppNotificationService.notificationsNotifier.value = [
          AppNotificationItem(
            id: '10',
            title: 'Antrean Kamu Terdaftar',
            message: 'Antrean nomor 5',
            time: 'Baru saja',
            category: NotificationCategory.antrean,
            isRead: false,
          ),
        ];
        AppNotificationService.unreadCountNotifier.value = 1;

        await SimrsService.logout();

        expect(recordedRequests.length, 1);
        expect(recordedRequests.first.method, 'POST');
        expect(recordedRequests.first.path, '/user/fcm-token/revoke');
        expect(
          recordedRequests.first.headers['Authorization'],
          'Bearer jwt-active-token',
        );
        expect(recordedRequests.first.data, {'device_type': 'android'});
        expect(AppNotificationService.notificationsNotifier.value, isEmpty);
        expect(AppNotificationService.unreadCountNotifier.value, 0);
        expect(SessionManager.isLoggedIn, isFalse);
        expect(SessionManager.token, isNull);
      },
    );
  });

  group('QA-10 & QA-11: Kalkulasi Jadwal Pengingat H-1 & Fallback Pagi', () {
    final wib = tz.getLocation('Asia/Jakarta');
    final sampleAntrean = AntreanAktifModel(
      nomorAntrean: '12',
      namaPasien: 'Pasien Uji',
      noRm: '347104100407951',
      poli: 'ANAK',
      dokter: 'dr. Mohammad Komarudin Sp.A',
      jam: '08:30 WIB',
      statusAntrean: 'Terjadwal',
      sisaAntrean: 0,
      tanggal: '5 Desember 2026',
      rawTanggal: '2026-12-05',
    );

    test(
      'QA-10: menjadwalkan pukul 19:00 WIB pada H-1 ketika waktu H-1 19:00 belum terlewati',
      () {
        final now = tz.TZDateTime(wib, 2026, 12, 4, 10, 0);
        final result = AppNotificationService.buildH1ReminderSchedule(
          sampleAntrean,
          now: now,
        );

        expect(result, isNotNull);
        expect(result!.scheduledAt, tz.TZDateTime(wib, 2026, 12, 4, 19, 0));
        expect(result.title, 'Pengingat Antrean Besok');
        expect(result.body, contains('Antrean no. 12 di ANAK'));
      },
    );

    test(
      'QA-11: fallback ke pukul 06:30 WIB hari pemeriksaan jika booking dibuat setelah 19:00 H-1',
      () {
        final now = tz.TZDateTime(wib, 2026, 12, 4, 20, 15);
        final result = AppNotificationService.buildH1ReminderSchedule(
          sampleAntrean,
          now: now,
        );

        expect(result, isNotNull);
        expect(result!.scheduledAt, tz.TZDateTime(wib, 2026, 12, 5, 6, 30));
        expect(result.title, 'Pengingat Antrean Hari Ini');
        expect(result.body, contains('Hari ini jadwal periksa kamu'));
      },
    );

    test(
      'QA-11: mengembalikan null (dibatalkan) jika target 19:00 H-1 dan 06:30 hari H sudah lewat',
      () {
        final now = tz.TZDateTime(wib, 2026, 12, 5, 7, 0);
        final result = AppNotificationService.buildH1ReminderSchedule(
          sampleAntrean,
          now: now,
        );

        expect(result, isNull);
      },
    );
  });

  group('QA-19, QA-20, & QA-21: NotificationCenterSheet Filter & Mark Read', () {
    Future<void> openSheetHarness(WidgetTester tester) async {
      await SessionManager.saveSession(
        token: 'jwt-valid-token',
        namaPasien: 'Pasien Uji',
        fsMr: '347104100407951',
      );
      await SessionManager.setNotificationEnabled(true);
      AppNotificationService.debugForceReadyForTest = true;
      AppNotificationService.isEnabledNotifier.value = true;

      ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) {
        recordedRequests.add(
          _RecordedRequest(
            method: options.method,
            path: options.path,
            headers: Map<String, dynamic>.from(options.headers),
            data: options.data,
          ),
        );

        if (options.method == 'GET' && options.path == '/notifikasi') {
          return _jsonResponse({
            'status': true,
            'unread_count': 2,
            'data': [
              {
                'id': '101',
                'title': 'Antrean Kamu Terdaftar',
                'message': 'Antrean kamu nomor 8 di ANAK.',
                'category': 'antrean',
                'route': AppRoutes.queueDetail,
                'is_read': false,
                'created_at': DateTime.now().toIso8601String(),
              },
              {
                'id': '102',
                'title': 'Pengingat Antrean Besok',
                'message': 'Besok giliran periksa kamu di ANAK.',
                'category': 'jadwal',
                'route': AppRoutes.queueDetail,
                'is_read': false,
                'created_at': DateTime.now().toIso8601String(),
              },
            ],
          });
        }

        if (options.method == 'POST' && options.path == '/notifikasi/read') {
          return _jsonResponse({
            'status': true,
            'message': 'Notifikasi ditandai sudah dibaca',
          });
        }

        return _jsonResponse({'status': true});
      });

      await tester.pumpWidget(
        MaterialApp(
          routes: {
            '/': (ctx) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () =>
                        AppNotificationService.showNotificationCenter(ctx),
                    child: const Text('Buka Notifikasi'),
                  ),
                ),
            AppRoutes.queueDetail: (_) => const Scaffold(
                  body: Center(child: Text('Halaman Detail Antrean')),
                ),
          },
        ),
      );

      await tester.tap(find.text('Buka Notifikasi'));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'QA-19: hanya menampilkan 3 filter chip khusus antrean dan memfilter daftar dengan benar',
      (tester) async {
        await openSheetHarness(tester);

        expect(find.text('Semua'), findsOneWidget);
        expect(find.text('Antrean'), findsOneWidget);
        expect(find.text('Pengingat H-1'), findsOneWidget);
        expect(find.text('Farmasi'), findsNothing);
        expect(find.text('Lab'), findsNothing);

        expect(find.text('Antrean Kamu Terdaftar'), findsOneWidget);
        expect(find.text('Pengingat Antrean Besok'), findsOneWidget);

        await tester.tap(find.text('Antrean'));
        await tester.pumpAndSettle();
        expect(find.text('Antrean Kamu Terdaftar'), findsOneWidget);
        expect(find.text('Pengingat Antrean Besok'), findsNothing);

        await tester.tap(find.text('Pengingat H-1'));
        await tester.pumpAndSettle();
        expect(find.text('Antrean Kamu Terdaftar'), findsNothing);
        expect(find.text('Pengingat Antrean Besok'), findsOneWidget);

        await tester.tap(find.text('Semua'));
        await tester.pumpAndSettle();
        expect(find.text('Antrean Kamu Terdaftar'), findsOneWidget);
        expect(find.text('Pengingat Antrean Besok'), findsOneWidget);
      },
    );

    testWidgets(
      'QA-20: tap item memicu POST /notifikasi/read dengan id, menurunkan unreadCount, dan menavigasi ke /queue-detail',
      (tester) async {
        await openSheetHarness(tester);
        expect(AppNotificationService.unreadCountNotifier.value, 2);

        await tester.tap(find.text('Antrean Kamu Terdaftar'));
        await tester.pumpAndSettle();

        final readPosts = recordedRequests
            .where((r) => r.method == 'POST' && r.path == '/notifikasi/read')
            .toList();
        expect(readPosts.length, 1);
        expect(readPosts.first.data, {'id': '101'});
        expect(AppNotificationService.unreadCountNotifier.value, 1);
        expect(AppNotificationService.notificationsNotifier.value[0].isRead, isTrue);
        expect(AppNotificationService.notificationsNotifier.value[1].isRead, isFalse);
        expect(find.text('Halaman Detail Antrean'), findsOneWidget);
      },
    );

    testWidgets(
      'QA-21: tap Tandai dibaca memicu POST /notifikasi/read dengan all: true dan menolkan unreadCount',
      (tester) async {
        await openSheetHarness(tester);
        expect(find.text('Tandai dibaca'), findsOneWidget);

        await tester.tap(find.text('Tandai dibaca'));
        await tester.pumpAndSettle();

        final readPosts = recordedRequests
            .where((r) => r.method == 'POST' && r.path == '/notifikasi/read')
            .toList();
        expect(readPosts.length, 1);
        expect(readPosts.first.data, {'all': true});
        expect(AppNotificationService.unreadCountNotifier.value, 0);
        expect(
          AppNotificationService.notificationsNotifier.value.every((n) => n.isRead),
          isTrue,
        );
        expect(find.text('Tandai dibaca'), findsNothing);
      },
    );
  });
}
