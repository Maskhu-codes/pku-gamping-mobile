import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pku_gamping_app/core/config/app_config.dart';
import 'package:pku_gamping_app/core/network/api_client.dart';
import 'package:pku_gamping_app/core/session/session_manager.dart';
import 'package:pku_gamping_app/services/pendaftaran_service.dart';
import 'package:pku_gamping_app/services/simrs_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RealHttpOverrides extends HttpOverrides {}

typedef _MockHandler = Future<ResponseBody> Function(RequestOptions options);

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

  late HttpClientAdapter originalAdapter;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SessionManager.init();
    ApiClient.setBaseUrl(AppConfig.localhostUrl);
    originalAdapter = ApiClient.dio.httpClientAdapter;
  });

  tearDown(() {
    ApiClient.dio.httpClientAdapter = originalAdapter;
  });

  ResponseBody jsonResponse(dynamic data, int statusCode) {
    return ResponseBody.fromString(
      jsonEncode(data),
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  group('🧪 TEST HARNESS: PendaftaranService & SimrsService', () {
    // =========================================================================
    // SKENARIO 1: SUKSES (HAPPY PATH 200 OK)
    // =========================================================================
    group('🟢 SKENARIO 1: Respon Sukses (200 OK)', () {
      test('1.1 getListPoli berhasil mem-parse daftar poli ketika backend 200 OK', () async {
        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) async {
          expect(options.path, '/layanan/list');
          return jsonResponse({
            'status': true,
            'message': 'Data poli berhasil diambil',
            'data': [
              {
                'fs_kd_layanan': 'POLI-001',
                'fs_nm_layanan': 'Poli Penyakit Dalam',
                'fs_keterangan': 'Layanan Spesialis Penyakit Dalam',
              },
              {
                'fs_kd_layanan': 'POLI-002',
                'fs_nm_layanan': 'Poli Anak',
                'fs_keterangan': 'Layanan Spesialis Anak',
              }
            ]
          }, 200);
        });

        final poliList = await PendaftaranService.getListPoli();

        expect(poliList.length, 2);
        expect(poliList[0].id, 'POLI-001');
        expect(poliList[0].nama, 'Poli Penyakit Dalam');
        expect(poliList[1].id, 'POLI-002');
        expect(poliList[1].nama, 'Poli Anak');
      });

      test('1.2 simpanBooking berhasil memproses pendaftaran dan mengembalikan nomor antrean', () async {
        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) async {
          expect(options.path, '/booking/simpan');
          return jsonResponse({
            'status': true,
            'message': 'Booking antrean berhasil',
            'data': {
              'fn_no_urut': 'A-012',
              'fs_kd_antrian': 'ANT-20261124-001',
              'no_booking': 'BOOK-99881',
            }
          }, 200);
        });

        final result = await PendaftaranService.simpanBooking(
          fsMr: '00123456',
          fdTglLahir: '1995-05-12',
          fsKdLayanan: 'POLI-001',
          fsKdPetugasMedis: 'DOK-007',
          fnHari: '2',
          fdTglAntrian: '2026-11-25',
          fsKdSesionPoli: 'SES-01',
          fsJamMulai: '08:00',
        );

        expect(result['fn_no_urut'], 'A-012');
        expect(result['fs_kd_antrian'], 'ANT-20261124-001');
        expect(result['no_booking'], 'BOOK-99881');
      });

      test('1.3 verifyOtp berhasil memvalidasi kode OTP 6 digit', () async {
        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) async {
          expect(options.path, '/auth/verifyOtp');
          final body = options.data as Map<String, dynamic>;
          expect(body['email'], 'pasien@example.com');
          expect(body['otp'], '654321');

          return jsonResponse({
            'status': true,
            'message': 'Verifikasi OTP berhasil',
            'reset_token': 'secure-token-abcdef123456',
          }, 200);
        });

        final res = await SimrsService.verifyOtp(
          email: 'pasien@example.com',
          otp: '654321',
        );

        expect(res['status'], true);
        expect(res['reset_token'], 'secure-token-abcdef123456');
      });
    });

    // =========================================================================
    // SKENARIO 2: SERVER DOWN 500 (INTERNAL SERVER ERROR)
    // =========================================================================
    group('🔴 SKENARIO 2: Server Down (HTTP 500 / SIMRS Failure)', () {
      test('2.1 getListPoli menangani respon 500 dan melempar Exception ramah pengguna', () async {
        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) async {
          return jsonResponse({
            'status': false,
            'message': 'Database SIMRS connection lost',
          }, 500);
        });

        expect(
          () => PendaftaranService.getListPoli(),
          throwsA(predicate((e) {
            expect(e, isA<Exception>());
            expect(e.toString(), contains('Database SIMRS connection lost'));
            return true;
          })),
        );
      });

      test('2.2 simpanBooking menangani crash backend 500 tanpa crash aplikasi', () async {
        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) async {
          // Simulasi server Apache/PHP crash mengembalikan 500 HTML
          return ResponseBody.fromString(
            'Internal Server Error (Fatal DB Crash)',
            500,
            headers: {
              Headers.contentTypeHeader: ['text/html'],
            },
          );
        });

        expect(
          () => PendaftaranService.simpanBooking(
            fsMr: '00123456',
            fdTglLahir: '1995-05-12',
            fsKdLayanan: 'POLI-001',
            fsKdPetugasMedis: 'DOK-007',
            fnHari: '2',
            fdTglAntrian: '2026-11-25',
            fsKdSesionPoli: 'SES-01',
            fsJamMulai: '08:00',
          ),
          throwsA(predicate((e) {
            expect(e, isA<Exception>());
            // ApiClient.extractErrorMessage mendeteksi status code >= 500
            expect(e.toString(), anyOf(
              contains('gangguan internal pada server SIMRS'),
              contains('Internal Server Error'),
            ));
            return true;
          })),
        );
      });

      test('2.3 verifyOtp menangani error 500 saat verifikasi ke server gagal', () async {
        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) async {
          return jsonResponse({
            'status': false,
            'message': 'Layanan autentikasi RS sedang pemeliharaan rutin',
          }, 500);
        });

        expect(
          () => SimrsService.verifyOtp(email: 'user@test.com', otp: '123456'),
          throwsA(predicate((e) {
            expect(e, isA<Exception>());
            expect(e.toString(), contains('Layanan autentikasi RS sedang pemeliharaan rutin'));
            return true;
          })),
        );
      });
    });

    // =========================================================================
    // SKENARIO 3: KONEKSI TERPUTUS / NETWORK TIMEOUT / SOCKET EXCEPTION
    // =========================================================================
    group('🟡 SKENARIO 3: Koneksi Terputus / Network Outage', () {
      test('3.1 getListPoli menangani DioException connectionError dengan pesan bantuan', () async {
        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionError,
            error: const SocketException('Failed host lookup / No route to host'),
            message: 'No internet connection',
          );
        });

        expect(
          () => PendaftaranService.getListPoli(),
          throwsA(predicate((e) {
            expect(e, isA<Exception>());
            expect(e.toString(), contains('Tidak dapat terhubung ke backend'));
            return true;
          })),
        );
      });

      test('3.2 simpanBooking menangani connectionTimeout saat internet lemot / RTO', () async {
        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionTimeout,
            message: 'Connection timed out after 20000ms',
          );
        });

        expect(
          () => PendaftaranService.simpanBooking(
            fsMr: '00123456',
            fdTglLahir: '1995-05-12',
            fsKdLayanan: 'POLI-001',
            fsKdPetugasMedis: 'DOK-007',
            fnHari: '2',
            fdTglAntrian: '2026-11-25',
            fsKdSesionPoli: 'SES-01',
            fsJamMulai: '08:00',
          ),
          throwsA(predicate((e) {
            expect(e, isA<Exception>());
            expect(e.toString(), contains('Waktu koneksi ke server habis (Timeout)'));
            return true;
          })),
        );
      });

      test('3.3 verifyOtp menangani receiveTimeout saat server tidak kunjung merespon', () async {
        ApiClient.dio.httpClientAdapter = _MockHttpClientAdapter((options) async {
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.receiveTimeout,
            message: 'Receive timeout after 20000ms',
          );
        });

        expect(
          () => SimrsService.verifyOtp(email: 'user@test.com', otp: '123456'),
          throwsA(predicate((e) {
            expect(e, isA<Exception>());
            expect(e.toString(), contains('Waktu koneksi ke server habis (Timeout)'));
            return true;
          })),
        );
      });
    });
  });
}
