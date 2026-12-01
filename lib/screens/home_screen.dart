import 'package:flutter/material.dart';
import 'package:pku_gamping_app/core/routes/app_router.dart';
import 'package:pku_gamping_app/core/routes/app_routes.dart';
import 'package:pku_gamping_app/core/session/session_manager.dart';
import 'package:pku_gamping_app/screens/home_widgets/home_brand_header.dart';
import 'package:pku_gamping_app/screens/home_widgets/home_constants.dart';
import 'package:pku_gamping_app/screens/home_widgets/home_emergency_contact.dart';
import 'package:pku_gamping_app/screens/home_widgets/home_guest_schedule_card.dart';
import 'package:pku_gamping_app/screens/home_widgets/home_news_section.dart';
import 'package:pku_gamping_app/screens/home_widgets/home_patient_header.dart';
import 'package:pku_gamping_app/screens/home_widgets/home_with_queue.dart';
import 'package:pku_gamping_app/screens/home_widgets/home_without_queue.dart';
import 'package:pku_gamping_app/screens/home_widgets/home_quick_links.dart';
import 'package:pku_gamping_app/screens/jadwal_screen.dart';
import 'package:pku_gamping_app/screens/profile_screen.dart';
import 'package:pku_gamping_app/screens/queue_screen.dart';
import 'package:pku_gamping_app/services/antrean_service.dart';
import 'package:pku_gamping_app/services/app_notification_service.dart';
import 'package:pku_gamping_app/widgets/app_bottom_nav.dart';
import 'package:pku_gamping_app/widgets/guest/guest_guard.dart';
import 'package:pku_gamping_app/widgets/notifications/home_notification_banner.dart';
import 'package:pku_gamping_app/widgets/top_notification.dart';

/// Screen Utama & Single Shell Navigation Hub RS PKU Gamping.
///
/// Menggunakan arsitektur modular dan reaktif dengan [IndexedStack]:
/// - Tab 0: Beranda (Patient Header, Menu Cepat, Berita, IGD).
/// - Tab 1: Antrean (Reaktif: [QueueScreen] saat ada antrean aktif, [QueueBlank] jika kosong).
/// - Tab 2: Tombol (+) Daftar (Membuka [PendaftaranScreen]).
/// - Tab 3: Jadwal Dokter ([JadwalScreen]).
/// - Tab 4: Profil Pasien ([ProfileScreen]).
///
/// Navigasi antar tab instan tanpa lag dan tanpa penumpukan memori rute.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.initialIndex = 0, this.notification});

  final int initialIndex;
  final TopNotificationType? notification;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.notification != null) {
        TopNotification.show(context, type: widget.notification!);
      }
      final pendingRoute = AppNotificationService.consumePendingRoute();
      if (pendingRoute != null && pendingRoute.isNotEmpty) {
        Navigator.pushNamed(context, pendingRoute);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);

    return Theme(
      data: baseTheme.copyWith(
        textTheme: baseTheme.textTheme.apply(fontFamily: kHomeFontFamily),
      ),
      child: Scaffold(
        backgroundColor: kHomePageBg,
        body: IndexedStack(
          index: _currentIndex,
          children: [
            // Tab 0: Beranda
            HomeTabContent(
              onLihatJadwal: () {
                setState(() => _currentIndex = 3);
              },
            ),

            // Tab 1: Antrean (Reaktif internal)
            const QueueScreen(embedded: true),

            // Tab 2: Slot FAB (+) Daftar (dummy placeholder)
            const SizedBox.shrink(),

            // Tab 3: Jadwal Dokter
            const JadwalScreen(embedded: true),

            // Tab 4: Profil Pasien
            const ProfileScreen(embedded: true),
          ],
        ),
        bottomNavigationBar: AppBottomNav(
          selectedIndex: _currentIndex,
          onItemSelected: (index) {
            if (index == 1 && SessionManager.isGuestMode) {
              if (!GuestGuard.check(context, featureName: 'Pantau Antrean')) {
                return;
              }
            }
            setState(() {
              _currentIndex = index;
            });
          },
          onDaftarPressed: () {
            if (!GuestGuard.check(context, featureName: 'Pendaftaran Layanan')) {
              return;
            }
            Navigator.pushNamed(context, AppRoutes.pendaftaran);
          },
        ),
      ),
    );
  }
}

/// Konten Utama Halaman Beranda (Scrollable) yang terisolasi sebagai widget
class HomeTabContent extends StatelessWidget {
  const HomeTabContent({super.key, this.onLihatJadwal});

  final VoidCallback? onLihatJadwal;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          // 1. Header Brand Bar (RS PKU Gamping & Notifikasi)
          const HomeBrandHeader(),

          // 2. Konten Scrollable Beranda
          Expanded(
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(overscroll: false),
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Banner Biru + Kartu Antrean Reaktif / Mode Tamu ──
                    if (SessionManager.isGuestMode)
                      HomePatientHeader(
                        namaPasien: 'Tamu Pengunjung',
                        noRm: '',
                        queueCard: HomeGuestScheduleCard(
                          onLihatJadwal: () => onLihatJadwal?.call(),
                          onMasukAkun: () {
                            SessionManager.setGuestMode(false);
                            Navigator.pushNamedAndRemoveUntil(
                              context,
                              AppRoutes.login,
                              (route) => false,
                            );
                          },
                        ),
                      )
                    else
                      ValueListenableBuilder<AntreanAktifModel?>(
                        valueListenable: AntreanService.antreanAktif,
                        builder: (context, antrean, _) {
                          if (antrean == null) {
                            return HomeWithoutQueue(
                              namaPasien: SessionManager.namaPasien,
                              noRm: SessionManager.noRm,
                              onDaftarPressed: () {
                                Navigator.pushNamed(
                                  context,
                                  AppRoutes.pendaftaran,
                                );
                              },
                            );
                          }

                          return HomeWithQueue(
                            antrean: antrean,
                            onPantauPressed: () {
                              Navigator.pushNamed(context, AppRoutes.queueDetail);
                            },
                          );
                        },
                      ),

                    // ── Banner Edukasi Notifikasi (Sebelum Aktif) ──
                    const HomeNotificationBanner(),

                    // ── Menu Cepat (Hasil Lab, Riwayat, Ambil Obat) ──
                    const HomeQuickLinks(),

                    // ── Section Informasi & Berita ──
                    const HomeNewsSection(),
                    const SizedBox(height: 24),

                    // ── Layanan Gawat Darurat (IGD 24 Jam) ──
                    const HomeEmergencyContact(),
                    const SizedBox(height: 28),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
