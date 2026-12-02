import 'package:flutter/material.dart';
import 'package:pku_gamping_app/core/routes/app_routes.dart';
import 'package:pku_gamping_app/core/session/session_manager.dart';
import 'package:pku_gamping_app/models/pendaftaran_model.dart';
import 'package:pku_gamping_app/screens/pendaftaran_widgets/pendaftaran_date_picker_sheet.dart';
import 'package:pku_gamping_app/services/pendaftaran_service.dart';
import 'package:pku_gamping_app/services/simrs_service.dart';
import 'package:pku_gamping_app/widgets/app_bottom_nav.dart';
import 'package:pku_gamping_app/widgets/guest/guest_guard.dart';
import 'package:pku_gamping_app/widgets/guest_login_prompt_dialog.dart';
import 'package:pku_gamping_app/widgets/hospital_brand_header.dart';
import 'package:pku_gamping_app/widgets/motion/app_motion.dart';
import 'jadwal_widgets/jadwal_constants.dart';
import 'jadwal_widgets/jadwal_dokter_list.dart';
import 'jadwal_widgets/jadwal_footer_note.dart';
import 'jadwal_widgets/jadwal_header.dart';
import 'jadwal_widgets/jadwal_poli_filter.dart';
import 'jadwal_widgets/jadwal_search_bar.dart';

/// Cache jadwal dokter (beserta slot 45 hari) untuk satu poliklinik.
class _DokterWithSlots {
  const _DokterWithSlots({
    required this.dokter,
    required this.slots,
  });

  final DokterPendaftaranModel dokter;
  final List<JadwalSlotModel> slots;
}

/// ─── Halaman Jadwal Dokter ───
///
/// Screen utama yang terintegrasi penuh dengan API SIMRS RS PKU Gamping:
/// - `GET /layanan/list` untuk daftar poliklinik
/// - `GET /dokter/list?fs_kd_layanan=...` untuk daftar dokter pada poli terpilih
/// - `GET /jadwal/list?fs_kd_layanan=...&fs_kd_petugas_medis=...` untuk jadwal 45 hari
class JadwalScreen extends StatefulWidget {
  const JadwalScreen({
    super.key,
    this.embedded = false,
    this.isGuestMode = false,
  });

  final bool embedded;
  final bool isGuestMode;

  @override
  State<JadwalScreen> createState() => _JadwalScreenState();
}

class _JadwalScreenState extends State<JadwalScreen> {
  static const _shortMonths = [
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

  String _searchQuery = '';

  // State data SIMRS
  List<PoliModel> _listPoli = [];
  PoliModel? _selectedPoli;
  bool _isLoadingPoli = true;
  bool _isLoadingJadwal = false;
  String? _errorMessage;

  // Cache dokter & slot 45 hari per fs_kd_layanan agar ganti poli cepat
  final Map<String, List<_DokterWithSlots>> _poliJadwalCache = {};
  List<_DokterWithSlots> _activeEntries = const [];
  int _loadRequestId = 0;

  @override
  void initState() {
    super.initState();
    _muatDaftarPoli();
  }

  /// Memuat daftar poliklinik asli dari SIMRS (`GET /layanan/list`)
  /// lalu otomatis memuat jadwal dokter untuk poli pertama yang tersedia.
  Future<void> _muatDaftarPoli({bool forceRefresh = false}) async {
    setState(() {
      _isLoadingPoli = true;
      _errorMessage = null;
    });

    try {
      final listPoli = await PendaftaranService.getListPoli();
      if (!mounted) return;

      PoliModel? nextPoli = _selectedPoli;
      if (nextPoli == null ||
          !listPoli.any((p) => p.id == nextPoli!.id)) {
        nextPoli = listPoli.isNotEmpty ? listPoli.first : null;
      }

      setState(() {
        _listPoli = listPoli;
        _selectedPoli = nextPoli;
        _isLoadingPoli = false;
      });

      if (nextPoli != null) {
        await _muatJadwalPoli(nextPoli, forceRefresh: forceRefresh);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingPoli = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  /// Memuat daftar dokter dan slot jadwal 45 hari untuk satu poli terpilih.
  Future<void> _muatJadwalPoli(
    PoliModel poli, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _poliJadwalCache.containsKey(poli.id)) {
      setState(() {
        _selectedPoli = poli;
        _activeEntries = _poliJadwalCache[poli.id]!;
        _isLoadingJadwal = false;
        _errorMessage = null;
      });
      return;
    }

    final requestId = ++_loadRequestId;
    setState(() {
      _selectedPoli = poli;
      _activeEntries = const [];
      _isLoadingJadwal = true;
      _errorMessage = null;
    });

    try {
      final doctors = await PendaftaranService.getListDokter(poliId: poli.id);
      if (!mounted || requestId != _loadRequestId) return;

      var failedCount = 0;
      Object? firstScheduleError;
      final dokterWithSlots = await Future.wait(
        doctors.map((dokter) async {
          try {
            final slots = await SimrsService.getJadwalDokter(
              fsKdLayanan: poli.id,
              fsKdPetugasMedis: dokter.id,
            );
            return _DokterWithSlots(dokter: dokter, slots: slots);
          } catch (e) {
            failedCount++;
            firstScheduleError ??= e;
            debugPrint(
              '[JadwalScreen] Gagal memuat jadwal dokter ${dokter.id}: $e',
            );
            return _DokterWithSlots(dokter: dokter, slots: const []);
          }
        }),
      );

      if (!mounted || requestId != _loadRequestId) return;

      if (doctors.isNotEmpty && failedCount == doctors.length) {
        _poliJadwalCache.remove(poli.id);
        setState(() {
          _activeEntries = const [];
          _isLoadingJadwal = false;
          _errorMessage = firstScheduleError
              .toString()
              .replaceFirst('Exception: ', '');
        });
        return;
      }

      if (failedCount == 0) {
        _poliJadwalCache[poli.id] = dokterWithSlots;
      } else {
        // Hindari cache parsial agar saat kembali ke poli ini jadwal yang gagal dimuat ulang.
        _poliJadwalCache.remove(poli.id);
      }

      setState(() {
        _activeEntries = dokterWithSlots;
        _isLoadingJadwal = false;
      });
    } catch (e) {
      if (!mounted || requestId != _loadRequestId) return;
      setState(() {
        _activeEntries = const [];
        _isLoadingJadwal = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _handleRefresh() async {
    _poliJadwalCache.clear();
    if (_listPoli.isEmpty || _selectedPoli == null) {
      await _muatDaftarPoli(forceRefresh: true);
    } else {
      await _muatJadwalPoli(_selectedPoli!, forceRefresh: true);
    }
  }

  StatusDokter _mapSlotStatus(JadwalSlotModel slot) {
    if (slot.isClosed) return StatusDokter.tutup;
    if (slot.isPenuh) return StatusDokter.penuh;
    if (slot.canBook) return StatusDokter.tersedia;
    return StatusDokter.selesai;
  }

  ({String mulai, String selesai}) _extractJamRange(JadwalSlotModel slot) {
    final cleanedJam = slot.jam.replaceAll('WIB', '').trim();
    if (cleanedJam.contains('-')) {
      final parts = cleanedJam.split('-');
      final mulai = parts.first.trim();
      final selesai = parts.length > 1 ? parts[1].trim() : '';
      if (mulai.isNotEmpty) {
        return (mulai: mulai, selesai: selesai);
      }
    }
    final fallbackMulai =
        slot.jamMulai.trim().isNotEmpty ? slot.jamMulai.trim() : cleanedJam;
    return (mulai: fallbackMulai, selesai: '');
  }

  String _formatShortDate(JadwalSlotModel slot) {
    final iso = slot.tanggal.trim();
    if (iso.isEmpty) return '';
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return slot.hariTanggal;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diffDays = DateTime(parsed.year, parsed.month, parsed.day).difference(today).inDays;
    if (diffDays == 0) return 'Hari Ini';
    if (diffDays == 1) return 'Besok';

    final mon = (parsed.month >= 1 && parsed.month <= 12)
        ? _shortMonths[parsed.month]
        : '${parsed.month}';
    final shortDay = slot.namaHari.trim().length >= 3
        ? '${slot.namaHari.trim().substring(0, 3)}, '
        : '';
    return '$shortDay${parsed.day} $mon';
  }

  String _formatJamText(({String mulai, String selesai}) jamRange) {
    if (jamRange.selesai.isNotEmpty) {
      return '${jamRange.mulai}–${jamRange.selesai} WIB';
    }
    if (jamRange.mulai.contains('WIB') || jamRange.mulai == '-') {
      return jamRange.mulai;
    }
    return '${jamRange.mulai} WIB';
  }

  /// Memfilter dokter pada poli terpilih berdasarkan kata kunci pencarian (tanpa terkunci tanggal).
  List<_DokterWithSlots> get _filteredEntries {
    final poli = _selectedPoli;
    if (poli == null || _activeEntries.isEmpty) return const [];

    final query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) return _activeEntries;

    return _activeEntries.where((entry) {
      return entry.dokter.nama.toLowerCase().contains(query) ||
          poli.nama.toLowerCase().contains(query);
    }).toList();
  }

  DokterJadwal _buildDokterCardModel(_DokterWithSlots entry, PoliModel poli) {
    final available = entry.slots
        .where((s) => s.canBook && !s.isPenuh && !s.isClosed)
        .toList();
    final primarySlot = available.isNotEmpty
        ? available.first
        : (entry.slots.isNotEmpty ? entry.slots.first : null);
    final distinctDays = (available.isNotEmpty ? available : entry.slots)
        .map((s) => s.tanggal.trim())
        .where((t) => t.isNotEmpty)
        .toSet()
        .length;

    if (primarySlot == null) {
      return DokterJadwal(
        nama: entry.dokter.nama,
        poli: poli.nama,
        jamMulai: '-',
        jamSelesai: '',
        fotoUrl: entry.dokter.fotoUrl,
        status: StatusDokter.selesai,
        fsKdLayanan: poli.id,
        fsKdPetugasMedis: entry.dokter.id,
        jadwalRingkas: 'Belum ada jadwal praktik',
      );
    }

    final jamRange = _extractJamRange(primarySlot);
    final shortDate = _formatShortDate(primarySlot);
    final jamText = _formatJamText(jamRange);
    final ringkas = shortDate.isNotEmpty ? '$shortDate • $jamText' : jamText;

    return DokterJadwal(
      nama: entry.dokter.nama,
      poli: poli.nama,
      jamMulai: jamRange.mulai,
      jamSelesai: jamRange.selesai,
      fotoUrl: entry.dokter.fotoUrl,
      status: _mapSlotStatus(primarySlot),
      fsKdLayanan: poli.id,
      fsKdPetugasMedis: entry.dokter.id,
      jadwalRingkas: ringkas,
      totalHariPraktik: distinctDays,
    );
  }

  void _openDoctor45DaySheet(
    _DokterWithSlots entry,
    DokterJadwal cardModel,
    PoliModel poli,
    bool isGuest,
  ) {
    final available = entry.slots.where(
      (s) => s.canBook && !s.isPenuh && !s.isClosed,
    );
    final initialIso = available.isNotEmpty
        ? available.first.tanggal.trim()
        : (entry.slots.isNotEmpty ? entry.slots.first.tanggal.trim() : null);

    PendaftaranDatePickerSheet.show(
      context: context,
      slots: entry.slots,
      selectedDateIso: initialIso,
      title: entry.dokter.nama,
      subtitle: poli.nama,
      keepOpenOnSelect: true,
      actionLabel: isGuest ? 'Masuk untuk Daftar Antrean' : 'Daftar Antrean',
      onDateSelected: (_) {},
      onBookPressed: (selectedIso) {
        Navigator.pop(context);
        if (isGuest) {
          GuestLoginPromptDialog.show(
            context,
            dokterName: entry.dokter.nama,
            poliName: poli.nama,
          );
          return;
        }
        Navigator.of(context).pushNamed(
          AppRoutes.pendaftaran,
          arguments: {
            'initialDokter': cardModel,
            if (selectedIso != null && selectedIso.trim().isNotEmpty)
              'initialTanggalIso': selectedIso.trim(),
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    final poliNames = _listPoli.map((p) => p.nama).toList();

    final isGuestSession = widget.isGuestMode || SessionManager.isGuest;
    final showStandaloneGuestChrome =
        widget.isGuestMode || (SessionManager.isGuest && !widget.embedded);

    return Theme(
      data: baseTheme.copyWith(
        textTheme: baseTheme.textTheme.apply(fontFamily: kFontFamily),
      ),
      child: Scaffold(
        backgroundColor: kPageBg,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // ── Brand Header ──
              HospitalBrandHeader(
                useGradient: true,
                leadingWidget: showStandaloneGuestChrome
                    ? IconButton(
                        icon: const Icon(
                          Icons.arrow_back_ios_new_rounded,
                          size: 18,
                        ),
                        color: kInk,
                        onPressed: () {
                          SessionManager.setGuestMode(false);
                          Navigator.of(context).pop();
                        },
                      )
                    : null,
                trailingWidget: showStandaloneGuestChrome
                    ? TextButton.icon(
                        onPressed: () {
                          Navigator.pushNamed(context, AppRoutes.login);
                        },
                        icon: const Icon(Icons.login_rounded, size: 16),
                        label: const Text(
                          'Masuk',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor: kPrimaryBlue,
                          backgroundColor: const Color(0xFFEFF6FF),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      )
                    : null,
              ),

              // ── Banner Mode Tamu ──
              if (isGuestSession)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xFFEFF6FF),
                    border: Border(
                      bottom: BorderSide(color: Color(0xFFDBEAFE), width: 1),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: Color(0xFFDBEAFE),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.info_outline_rounded,
                          size: 16,
                          color: Color(0xFF0D4FC1),
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Mode Tamu: Pilih poli & ketuk dokter untuk lihat jadwal 45 hari. Masuk untuk mendaftar antrean.',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF1E40AF),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // ── Konten Scrollable ──
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _handleRefresh,
                  color: kPrimaryBlue,
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context)
                        .copyWith(overscroll: false),
                    child: SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(
                        parent: ClampingScrollPhysics(),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 1. Judul + Subtitle
                          const JadwalHeader(),
                          const SizedBox(height: 20),

                          // 2. Section "Jadwal Dokter" + Label
                          _buildSectionTitle(),
                          const SizedBox(height: 14),

                          // 3. Search Bar
                          JadwalSearchBar(
                            onChanged: (value) {
                              setState(() => _searchQuery = value);
                            },
                          ),
                          const SizedBox(height: 16),

                          // 4. Poli Filter (Pilih Poli -> Langsung Lihat Semua Dokter)
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            child: _isLoadingPoli
                                ? const PoliChipsSkeleton(
                                    key: ValueKey('poli_chips_skeleton'),
                                  )
                                : poliNames.isNotEmpty
                                    ? JadwalPoliFilter(
                                        key: const ValueKey('poli_chips_data'),
                                        poliList: poliNames,
                                        selectedPoli: _selectedPoli?.nama ?? '',
                                        includeAllOption: false,
                                        onPoliSelected: (poliNama) {
                                          final target = _listPoli.firstWhere(
                                            (p) => p.nama == poliNama,
                                            orElse: () => _listPoli.first,
                                          );
                                          _muatJadwalPoli(target);
                                        },
                                      )
                                    : const SizedBox.shrink(),
                          ),
                          const SizedBox(height: 20),

                          // 5. Daftar Dokter / Loading / Error State
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            child: _buildJadwalContent(isGuestSession),
                          ),
                          const SizedBox(height: 20),

                          // 7. Footer Note
                          const JadwalFooterNote(),
                          const SizedBox(height: 28),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // ── Bottom Navigation atau Sticky Action untuk Tamu ──
              if (!widget.embedded && !showStandaloneGuestChrome)
                AppBottomNav(
                  selectedIndex: 3,
                  onItemSelected: (index) {
                    if (index == 3) return;
                    Navigator.pushNamedAndRemoveUntil(
                      context,
                      AppRoutes.home,
                      (route) => false,
                      arguments: {'initialIndex': index},
                    );
                  },
                  onDaftarPressed: () {
                    if (!GuestGuard.check(
                      context,
                      featureName: 'pendaftaran layanan',
                      message:
                          'Untuk melakukan booking jadwal dokter dan pendaftaran layanan, Anda harus masuk ke akun pasien terlebih dahulu.',
                    )) {
                      return;
                    }
                    Navigator.pushNamed(context, AppRoutes.pendaftaran);
                  },
                )
              else if (showStandaloneGuestChrome)
                SafeArea(
                  top: false,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(
                        top: BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pushNamed(context, AppRoutes.login);
                        },
                        icon: const Icon(Icons.login_rounded, size: 20),
                        label: const Text(
                          'Masuk untuk Mendaftar Antrean',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kPrimaryBlue,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildJadwalContent(bool isGuest) {
    if (_isLoadingPoli || _isLoadingJadwal) {
      return const JadwalDokterListSkeleton(
        key: ValueKey('jadwal_content_loading'),
      );
    }

    if (_errorMessage != null) {
      return Container(
        key: const ValueKey('jadwal_content_error'),
        margin: const EdgeInsets.symmetric(horizontal: 24),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kCardBorder),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: Color(0xFFDC2626),
              size: 40,
            ),
            const SizedBox(height: 12),
            const Text(
              'Gagal Memuat Jadwal',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: kInk,
                fontFamily: kFontFamily,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                color: kMuted,
                height: 1.4,
                fontFamily: kFontFamily,
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () {
                if (_listPoli.isEmpty || _selectedPoli == null) {
                  _muatDaftarPoli(forceRefresh: true);
                } else {
                  _muatJadwalPoli(_selectedPoli!, forceRefresh: true);
                }
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Coba Lagi'),
              style: ElevatedButton.styleFrom(
                backgroundColor: kPrimaryBlue,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final poli = _selectedPoli;
    final entries = _filteredEntries;
    if (poli == null || entries.isEmpty) {
      return const JadwalDokterList(dokterList: []);
    }

    final entryByDokterId = {for (final e in entries) e.dokter.id: e};
    final cards = entries.map((e) => _buildDokterCardModel(e, poli)).toList();

    return JadwalDokterList(
      dokterList: cards,
      onDokterTap: (card) {
        final entry = entryByDokterId[card.fsKdPetugasMedis];
        if (entry != null) {
          _openDoctor45DaySheet(entry, card, poli, isGuest);
        }
      },
    );
  }

  /// Sub-header section "Jadwal Dokter" dengan label keterangan.
  Widget _buildSectionTitle() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text(
            'Jadwal Dokter',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: kInk,
            ),
          ),
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  color: kGreenStatus,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              const Text(
                'Data Terkini',
                style: TextStyle(
                  fontSize: 12,
                  color: kGreenStatus,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
