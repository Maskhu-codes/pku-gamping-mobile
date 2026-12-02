import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:pku_gamping_app/core/config/app_config.dart';
import 'package:pku_gamping_app/core/network/api_client.dart';
import 'package:pku_gamping_app/core/routes/app_routes.dart';
import 'package:pku_gamping_app/core/session/session_manager.dart';
import 'package:pku_gamping_app/models/dokter_jadwal_model.dart';
import 'package:pku_gamping_app/models/pendaftaran_model.dart';
import 'package:pku_gamping_app/screens/jadwal_screen.dart';
import 'package:pku_gamping_app/screens/login_screen.dart';
import 'package:pku_gamping_app/services/pendaftaran_service.dart';
import 'package:pku_gamping_app/services/simrs_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RealHttpOverrides extends HttpOverrides {}

typedef _MockHandler = ResponseBody Function(RequestOptions options);

class _MockHttpClientAdapter implements HttpClientAdapter {
  _MockHttpClientAdapter(this.handler);

  final _MockHandler handler;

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _RealHttpOverrides();

  setUpAll(() {
    ApiClient.setBaseUrl(AppConfig.localhostUrl);
  });

  group('JadwalSlotModel.fromJson tests', () {
    test('parses closed slot correctly (is_closed: true, can_book: false)', () {
      final json = {
        'FS_KD_DOKTER': 'S379',
        'FN_NO_URUT': '3',
        'FS_JAM_MULAI': '13:00',
        'FS_JAM_SELESAI': '14:00',
        'FS_KD_LAYANAN': 'P003',
        'FN_HARI': '7',
        'FN_MAX': '100',
        'fd_tgl': '2026-11-14',
        'fs_nm_hari': 'Sabtu',
        'is_closed': true,
        'is_full': false,
        'can_book': false,
        'terdaftar': 2,
      };

      final slot = JadwalSlotModel.fromJson(json);
      expect(slot.tanggal, '2026-11-14');
      expect(slot.namaHari, 'Sabtu');
      expect(slot.hariTanggal, 'Sabtu, 14 November 2026');
      expect(slot.jam, '13:00 - 14:00 WIB');
      expect(slot.totalKuota, 100);
      expect(slot.terdaftar, 2);
      expect(slot.sisaKuota, 98);
      expect(slot.isClosed, isTrue);
      expect(slot.isPenuh, isFalse);
      expect(slot.canBook, isFalse);
      expect(slot.kuotaLabel, 'Poli Tutup');
      expect(slot.statusLabel, 'Poli Tutup');
    });

    test('parses available slot correctly (is_closed: false, can_book: true)', () {
      final json = {
        'FS_KD_DOKTER': 'S379',
        'FN_NO_URUT': '1',
        'FS_JAM_MULAI': '16:00',
        'FS_JAM_SELESAI': '18:00',
        'FS_KD_LAYANAN': 'P003',
        'FN_HARI': '2',
        'FN_MAX': '50',
        'fd_tgl': '2026-11-16',
        'fs_nm_hari': 'Senin',
        'is_closed': false,
        'is_full': false,
        'can_book': true,
        'terdaftar': 5,
      };

      final slot = JadwalSlotModel.fromJson(json);
      expect(slot.tanggal, '2026-11-16');
      expect(slot.namaHari, 'Senin');
      expect(slot.hariTanggal, 'Senin, 16 November 2026');
      expect(slot.jam, '16:00 - 18:00 WIB');
      expect(slot.totalKuota, 50);
      expect(slot.terdaftar, 5);
      expect(slot.sisaKuota, 45);
      expect(slot.isClosed, isFalse);
      expect(slot.isPenuh, isFalse);
      expect(slot.canBook, isTrue);
      expect(slot.kuotaLabel, 'Sisa 45/50');
      expect(slot.statusLabel, 'Tersedia');
    });

    test('parses full slot correctly (is_full: true, can_book: false)', () {
      final json = {
        'FS_KD_DOKTER': 'S379',
        'FN_MAX': '30',
        'fd_tgl': '2026-11-18',
        'fs_nm_hari': 'Rabu',
        'is_closed': false,
        'is_full': true,
        'can_book': false,
        'terdaftar': 30,
      };

      final slot = JadwalSlotModel.fromJson(json);
      expect(slot.isClosed, isFalse);
      expect(slot.isPenuh, isTrue);
      expect(slot.canBook, isFalse);
      expect(slot.kuotaLabel, 'Penuh');
      expect(slot.statusLabel, 'Penuh');
    });
  });

  group('PROMPT 15 - SimrsService.getJadwalDokter() Real API tests', () {
    test('returns empty list if params are missing or empty', () async {
      final empty1 = await SimrsService.getJadwalDokter();
      expect(empty1, isEmpty);

      final empty2 = await SimrsService.getJadwalDokter(
        fsKdLayanan: 'P003',
        fsKdPetugasMedis: '',
      );
      expect(empty2, isEmpty);
    });

    test('fetches real 45-day schedule for Poli Anak (P003) & dr. Gina Puspita (S379)', () async {
      final listJadwal = await SimrsService.getJadwalDokter(
        fsKdLayanan: 'P003',
        fsKdPetugasMedis: 'S379',
      );

      expect(listJadwal, isNotEmpty);
      // The doctor practices multiple days per week across 45 days
      expect(listJadwal.length, greaterThanOrEqualTo(10));

      final first = listJadwal.first;
      expect(first.tanggal, isNotEmpty);
      expect(first.namaHari, isNotEmpty);
      expect(first.hariTanggal, isNotEmpty);
      expect(first.jam, isNotEmpty);
      expect(first.totalKuota, greaterThan(0));

      // Verifikasi parsing status can_book, is_full, is_closed
      for (final slot in listJadwal) {
        expect(slot.statusLabel, isIn(['Tersedia', 'Penuh', 'Poli Tutup']));
        if (slot.isClosed || slot.isPenuh) {
          expect(slot.canBook, isFalse);
        } else {
          expect(slot.canBook, isTrue);
        }
      }
    }, tags: ['live_db']);

    test('PendaftaranService.getJadwalDokter forwards to SimrsService and returns valid slots', () async {
      final listJadwal = await PendaftaranService.getJadwalDokter(
        poliId: 'P003',
        dokterId: 'S379',
      );

      expect(listJadwal, isNotEmpty);
      expect(listJadwal.first.kdLayanan, 'P003');
      expect(listJadwal.first.kdDokter, 'S379');
    }, tags: ['live_db']);
  });

  group('JadwalScreen SIMRS Integration Widget Tests', () {
    late HttpClientAdapter originalAdapter;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await SessionManager.init();
      originalAdapter = ApiClient.dio.httpClientAdapter;
    });

    tearDown(() async {
      ApiClient.dio.httpClientAdapter = originalAdapter;
      await SessionManager.clearSession();
    });

    ResponseBody jsonOk(Map<String, dynamic> data) => ResponseBody.fromString(
          jsonEncode(data),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );

    testWidgets(
      'Memuat poli & seluruh dokter, membuka kalender 45 hari saat tap dokter, dan meneruskan tanggal ke PendaftaranScreen',
      (tester) async {
        final now = DateTime.now();
        final todayStr = DateFormat('yyyy-MM-dd').format(now);
        final day10 = DateTime(now.year, now.month, now.day + 10);
        final day17 = DateTime(now.year, now.month, now.day + 17);
        final day10Str = DateFormat('yyyy-MM-dd').format(day10);
        final day17Str = DateFormat('yyyy-MM-dd').format(day17);

        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) {
          if (options.path.contains('/layanan/list')) {
            return jsonOk({
              'status': true,
              'data': [
                {'fs_kd_layanan': 'P003', 'fs_nm_layanan': 'ANAK'},
                {'fs_kd_layanan': 'P001', 'fs_nm_layanan': 'DALAM'},
              ],
            });
          }
          if (options.path.contains('/dokter/list')) {
            return jsonOk({
              'status': true,
              'data': [
                {
                  'fs_kd_peg': 'S379',
                  'fs_nm_peg': 'dr. Gina Puspita, Sp.A',
                  'fs_kd_layanan': 'P003',
                  'fs_nm_layanan': 'ANAK',
                },
                {
                  'fs_kd_peg': 'S380',
                  'fs_nm_peg': 'dr. Penuh Test, Sp.A',
                  'fs_kd_layanan': 'P003',
                  'fs_nm_layanan': 'ANAK',
                },
                {
                  'fs_kd_peg': 'S381',
                  'fs_nm_peg': 'dr. Minggu Depan, Sp.A',
                  'fs_kd_layanan': 'P003',
                  'fs_nm_layanan': 'ANAK',
                },
              ],
            });
          }
          if (options.path.contains('/jadwal/list')) {
            final kdMedis = options.queryParameters['fs_kd_petugas_medis'];
            if (kdMedis == 'S379') {
              return jsonOk({
                'status': true,
                'data': [
                  {
                    'FS_KD_DOKTER': 'S379',
                    'FS_KD_LAYANAN': 'P003',
                    'FS_JAM_MULAI': '08:00',
                    'FS_JAM_SELESAI': '11:00',
                    'FN_MAX': '30',
                    'fd_tgl': todayStr,
                    'is_closed': false,
                    'is_full': false,
                    'can_book': true,
                    'terdaftar': 5,
                  },
                ],
              });
            }
            if (kdMedis == 'S381') {
              return jsonOk({
                'status': true,
                'data': [
                  {
                    'FS_KD_DOKTER': 'S381',
                    'FS_KD_LAYANAN': 'P003',
                    'FS_JAM_MULAI': '09:00',
                    'FS_JAM_SELESAI': '11:00',
                    'FN_MAX': '20',
                    'fd_tgl': day10Str,
                    'is_closed': false,
                    'is_full': false,
                    'can_book': true,
                    'terdaftar': 2,
                  },
                  {
                    'FS_KD_DOKTER': 'S381',
                    'FS_KD_LAYANAN': 'P003',
                    'FS_JAM_MULAI': '15:00',
                    'FS_JAM_SELESAI': '17:00',
                    'FN_MAX': '20',
                    'fd_tgl': day17Str,
                    'is_closed': false,
                    'is_full': false,
                    'can_book': true,
                    'terdaftar': 1,
                  },
                ],
              });
            }
            return jsonOk({
              'status': true,
              'data': [
                {
                  'FS_KD_DOKTER': 'S380',
                  'FS_KD_LAYANAN': 'P003',
                  'FS_JAM_MULAI': '13:00',
                  'FS_JAM_SELESAI': '15:00',
                  'FN_MAX': '20',
                  'fd_tgl': todayStr,
                  'is_closed': false,
                  'is_full': true,
                  'can_book': false,
                  'terdaftar': 20,
                },
              ],
            });
          }
          return ResponseBody.fromString('{}', 404);
        });

        DokterJadwal? navigatedDokter;
        String? navigatedTanggalIso;
        await tester.pumpWidget(
          MaterialApp(
            home: const JadwalScreen(embedded: true),
            onGenerateRoute: (settings) {
              if (settings.name == AppRoutes.pendaftaran) {
                final args = settings.arguments as Map<String, dynamic>?;
                navigatedDokter = args?['initialDokter'] as DokterJadwal?;
                navigatedTanggalIso = args?['initialTanggalIso'] as String?;
                return MaterialPageRoute(
                  builder: (_) => const Scaffold(body: Text('Pendaftaran Target')),
                );
              }
              return null;
            },
          ),
        );
        await tester.pumpAndSettle();

        // Tidak ada dokter dummy statis
        expect(find.text('dr. H. Ahmad Farhan, Sp.PD'), findsNothing);
        // Semua dokter poli tampil meski dokter S381 baru praktik > 7 hari ke depan
        expect(find.text('dr. Gina Puspita, Sp.A'), findsOneWidget);
        expect(find.text('dr. Penuh Test, Sp.A'), findsOneWidget);
        expect(find.text('dr. Minggu Depan, Sp.A'), findsOneWidget);
        expect(find.text('Tersedia'), findsNWidgets(2));
        expect(find.text('Penuh'), findsOneWidget);

        // Tap dokter yang praktiknya di minggu ke-2 -> buka kalender 45 hari
        await tester.tap(find.text('dr. Minggu Depan, Sp.A'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('pendaftaran_date_picker_sheet')), findsOneWidget);
        expect(find.textContaining('09:00 - 11:00 WIB'), findsOneWidget);

        if (day17.month != day10.month) {
          await tester.tap(find.byIcon(Icons.chevron_right_rounded));
          await tester.pumpAndSettle();
        }
        final day17Finder = find.byKey(Key('calendar_day_$day17Str'));
        await tester.ensureVisible(day17Finder);
        await tester.pumpAndSettle();
        await tester.tap(day17Finder);
        await tester.pumpAndSettle();
        expect(find.textContaining('15:00 - 17:00 WIB'), findsOneWidget);

        await tester.tap(find.text('Daftar Antrean'));
        await tester.pumpAndSettle();

        expect(navigatedDokter, isNotNull);
        expect(navigatedDokter!.fsKdLayanan, 'P003');
        expect(navigatedDokter!.fsKdPetugasMedis, 'S381');
        expect(navigatedTanggalIso, day17Str);
      },
    );

    testWidgets(
      'Mode Tamu dapat melihat kalender 45 hari dokter dan baru muncul dialog login saat ketuk Daftar',
      (tester) async {
        await SessionManager.setGuestMode(true);
        final futureStr = DateFormat('yyyy-MM-dd')
            .format(DateTime.now().add(const Duration(days: 12)));

        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) {
          if (options.path.contains('/layanan/list')) {
            return jsonOk({
              'status': true,
              'data': [
                {'fs_kd_layanan': 'P001', 'fs_nm_layanan': 'DALAM'},
              ],
            });
          }
          if (options.path.contains('/dokter/list')) {
            return jsonOk({
              'status': true,
              'data': [
                {
                  'fs_kd_peg': 'S100',
                  'fs_nm_peg': 'dr. Tamu Test, Sp.PD',
                  'fs_kd_layanan': 'P001',
                  'fs_nm_layanan': 'DALAM',
                },
              ],
            });
          }
          if (options.path.contains('/jadwal/list')) {
            return jsonOk({
              'status': true,
              'data': [
                {
                  'FS_KD_DOKTER': 'S100',
                  'FS_KD_LAYANAN': 'P001',
                  'FS_JAM_MULAI': '09:00',
                  'FS_JAM_SELESAI': '12:00',
                  'FN_MAX': '25',
                  'fd_tgl': futureStr,
                  'is_closed': false,
                  'is_full': false,
                  'can_book': true,
                  'terdaftar': 3,
                },
              ],
            });
          }
          return ResponseBody.fromString('{}', 404);
        });

        await tester.pumpWidget(
          const MaterialApp(
            home: JadwalScreen(embedded: true, isGuestMode: true),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('dr. Tamu Test, Sp.PD'));
        await tester.pumpAndSettle();

        // Kalender 45 hari terbuka untuk tamu tanpa langsung terblokir dialog login
        expect(find.byKey(const Key('pendaftaran_date_picker_sheet')), findsOneWidget);
        expect(find.textContaining('09:00 - 12:00 WIB'), findsOneWidget);
        expect(find.text('Masuk untuk Daftar Antrean'), findsOneWidget);
        expect(find.text('Akses Pendaftaran Terbatas'), findsNothing);

        // Saat tamu mengetuk tombol daftar di dalam sheet, baru tampil dialog login
        await tester.tap(find.text('Masuk untuk Daftar Antrean'));
        await tester.pumpAndSettle();
        expect(find.text('Akses Pendaftaran Terbatas'), findsOneWidget);
      },
    );

    testWidgets('Menampilkan error state dan tombol Coba Lagi saat gagal memuat API', (tester) async {
      ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((_) {
        return ResponseBody.fromString(
          jsonEncode({'status': false, 'message': 'Server SIMRS bermasalah'}),
          500,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: JadwalScreen(embedded: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Gagal Memuat Jadwal'), findsOneWidget);
      expect(find.text('Coba Lagi'), findsOneWidget);
    });

    testWidgets(
      'Error /jadwal/list tidak tersimpan di cache sehingga pindah poli dan balik lagi memuat ulang jadwal',
      (tester) async {
        final now = DateTime.now();
        final futureStr =
            DateFormat('yyyy-MM-dd').format(DateTime(now.year, now.month, now.day + 5));
        var failAnakJadwal = true;

        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) {
          if (options.path.contains('/layanan/list')) {
            return jsonOk({
              'status': true,
              'data': [
                {'fs_kd_layanan': 'P003', 'fs_nm_layanan': 'ANAK'},
                {'fs_kd_layanan': 'P001', 'fs_nm_layanan': 'DALAM'},
              ],
            });
          }
          if (options.path.contains('/dokter/list')) {
            final poli = options.queryParameters['fs_kd_layanan'];
            if (poli == 'P003') {
              return jsonOk({
                'status': true,
                'data': [
                  {
                    'fs_kd_peg': 'S379',
                    'fs_nm_peg': 'dr. Gina Puspita, Sp.A',
                    'fs_kd_layanan': 'P003',
                    'fs_nm_layanan': 'ANAK',
                  },
                ],
              });
            }
            return jsonOk({
              'status': true,
              'data': [
                {
                  'fs_kd_peg': 'S100',
                  'fs_nm_peg': 'dr. Barkah, Sp.PD',
                  'fs_kd_layanan': 'P001',
                  'fs_nm_layanan': 'DALAM',
                },
              ],
            });
          }
          if (options.path.contains('/jadwal/list')) {
            final poli = options.queryParameters['fs_kd_layanan'];
            if (poli == 'P003' && failAnakJadwal) {
              return ResponseBody.fromString(
                jsonEncode({'status': false, 'message': 'Timeout SIMRS'}),
                500,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              );
            }
            return jsonOk({
              'status': true,
              'data': [
                {
                  'FS_KD_DOKTER': options.queryParameters['fs_kd_petugas_medis'],
                  'FS_KD_LAYANAN': poli,
                  'FS_JAM_MULAI': '16:00',
                  'FS_JAM_SELESAI': '18:00',
                  'FN_MAX': '20',
                  'fd_tgl': futureStr,
                  'is_closed': false,
                  'is_full': false,
                  'can_book': true,
                  'terdaftar': 1,
                },
              ],
            });
          }
          return ResponseBody.fromString('{}', 404);
        });

        await tester.pumpWidget(
          const MaterialApp(
            home: JadwalScreen(embedded: true),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Gagal Memuat Jadwal'), findsOneWidget);
        expect(find.text('Belum ada jadwal praktik'), findsNothing);

        // Perbaiki response ANAK, pindah ke DALAM, lalu kembali ke ANAK
        failAnakJadwal = false;
        await tester.tap(find.text('ANAK'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('DALAM').last);
        await tester.pumpAndSettle();
        expect(find.text('dr. Barkah, Sp.PD'), findsOneWidget);

        await tester.tap(find.text('DALAM').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('ANAK').last);
        await tester.pumpAndSettle();

        expect(find.text('dr. Gina Puspita, Sp.A'), findsOneWidget);
        expect(find.textContaining('16:00–18:00 WIB'), findsOneWidget);
      },
    );

    testWidgets(
      'Empty state pencarian jadwal menampilkan pesan poli atau pencarian (tanpa hari)',
      (tester) async {
        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) {
          if (options.path.contains('/layanan/list')) {
            return jsonOk({
              'status': true,
              'data': [
                {'fs_kd_layanan': 'P003', 'fs_nm_layanan': 'ANAK'},
              ],
            });
          }
          if (options.path.contains('/dokter/list')) {
            return jsonOk({'status': true, 'data': []});
          }
          return ResponseBody.fromString('{}', 404);
        });

        await tester.pumpWidget(
          const MaterialApp(home: JadwalScreen(embedded: true)),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Belum ada dokter atau jadwal praktik\npada poli atau pencarian ini.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Login setelah didorong dari Mode Tamu menghapus back stack sebelumnya',
      (tester) async {
        await SessionManager.setGuestMode(true);
        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) {
          if (options.path.contains('/auth/login')) {
            return jsonOk({
              'status': true,
              'token': 'jwt-after-guest',
              'data': {
                'fs_mr': '001122',
                'fs_nm_pasien': 'Pasien Login',
                'fs_email': 'pasien@example.com',
              },
            });
          }
          return ResponseBody.fromString('{}', 404);
        });

        await tester.pumpWidget(
          MaterialApp(
            routes: {
              AppRoutes.login: (_) => const LoginScreen(),
              AppRoutes.home: (_) => const Scaffold(body: Text('HOME_ROOT')),
            },
            home: Builder(
              builder: (ctx) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.pushNamed(ctx, AppRoutes.login),
                  child: const Text('STALE_GUEST_SCREEN'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('STALE_GUEST_SCREEN'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextFormField).first,
          'pasien@example.com',
        );
        await tester.enterText(find.byType(TextFormField).last, 'secret123');
        final masukBtn = find.text('Masuk');
        await tester.ensureVisible(masukBtn);
        await tester.tap(masukBtn);
        await tester.pumpAndSettle();

        expect(find.text('HOME_ROOT'), findsOneWidget);
        expect(find.text('STALE_GUEST_SCREEN'), findsNothing);
        expect(
          Navigator.of(tester.element(find.text('HOME_ROOT'))).canPop(),
          isFalse,
        );
      },
    );
  });
}

