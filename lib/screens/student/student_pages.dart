import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../models/student_models.dart';
import '../../services/student_service.dart';
import '../../theme/app_theme.dart';

class StudentQrPage extends StatefulWidget {
  final StudentService service;
  const StudentQrPage({super.key, required this.service});

  @override
  State<StudentQrPage> createState() => _StudentQrPageState();
}

class _StudentQrPageState extends State<StudentQrPage> {
  bool _scannerOpen = true;
  bool _busy = false;
  Map<String, dynamic>? _result;
  final _manualCtrl = TextEditingController();

  @override
  void dispose() {
    _manualCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleScan(String raw) async {
    if (_busy || raw.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _scannerOpen = false;
    });
    try {
      final res = await widget.service.scanKioskQr(raw);
      if (mounted) setState(() => _result = res);
    } catch (e) {
      if (mounted) {
        setState(() => _result = {'ok': false, 'message': 'Gagal scan: $e'});
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final attended = widget.service.hasAttendedToday;
    final todayRec = widget.service.todayAttendance;

    return Scaffold(
      appBar: AppBar(title: const Text('Scan QR Absensi')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          if (attended && _result == null)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: AppTheme.border),
              ),
              child: Column(
                children: [
                  Image.asset(
                    'icon-app/Student-Gif Icon/approved.gif',
                    width: 110,
                    height: 110,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Kamu sudah hadir hari ini',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  if (todayRec != null)
                    Text(
                      'Pukul ${DateFormat('HH:mm:ss').format(todayRec.scannedAt)}',
                      style: const TextStyle(
                        color: AppTheme.emerald,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_scannerOpen)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: SizedBox(
                      height: 260,
                      child: MobileScanner(
                        onDetect: (cap) {
                          final code = cap.barcodes.firstOrNull?.rawValue;
                          if (code != null && code.isNotEmpty) _handleScan(code);
                        },
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => setState(() => _scannerOpen = !_scannerOpen),
                  icon: Icon(_scannerOpen ? Icons.stop : Icons.qr_code_scanner),
                  label: Text(_scannerOpen ? 'Tutup Kamera' : 'Buka Kamera Scan QR'),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _manualCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Atau tempel kode QR layar (k1|...)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: _busy ? null : () => _handleScan(_manualCtrl.text),
                      child: const Text('Kirim'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_result != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _result!['ok'] == true
                    ? const Color(0xFFECFDF5)
                    : const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _result!['ok'] == true ? AppTheme.emerald : AppTheme.crimson,
                ),
              ),
              child: Text(
                (_result!['message'] ?? '').toString(),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: _result!['ok'] == true ? AppTheme.emerald : AppTheme.crimson,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class StudentTasksPage extends StatefulWidget {
  final StudentService service;
  const StudentTasksPage({super.key, required this.service});

  @override
  State<StudentTasksPage> createState() => _StudentTasksPageState();
}

class _StudentTasksPageState extends State<StudentTasksPage> {
  int _filter = 0; // 0: Semua, 1: Belum, 2: Dikumpul, 3: Terlambat

  @override
  Widget build(BuildContext context) {
    final all = widget.service.assignments;
    final filtered = all.where((a) {
      if (_filter == 1) return !a.isSubmitted;
      if (_filter == 2) return a.isSubmitted && !a.myIsLate;
      if (_filter == 3) return a.myIsLate || (a.isPastDeadline && !a.isSubmitted);
      return true;
    }).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Tugas Kelas')),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                _FilterChipBtn('Semua', _filter == 0, () => setState(() => _filter = 0)),
                const SizedBox(width: 8),
                _FilterChipBtn('Belum Dikerjakan', _filter == 1, () => setState(() => _filter = 1)),
                const SizedBox(width: 8),
                _FilterChipBtn('Sudah Dikumpul', _filter == 2, () => setState(() => _filter = 2)),
                const SizedBox(width: 8),
                _FilterChipBtn('Terlambat', _filter == 3, () => setState(() => _filter = 3)),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                if (filtered.isEmpty)
                  const Text('Tidak ada tugas pada filter ini.')
                else
                  ...filtered.map((a) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: AppTheme.royalBlue.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  a.subject,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.royalBlue,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              if (a.myIsLate)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF2F2),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text(
                                    'Terlambat',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.crimson,
                                    ),
                                  ),
                                ),
                              const Spacer(),
                              Text(
                                a.isLocked
                                    ? 'Terkunci'
                                    : DateFormat('dd MMM, HH:mm').format(a.dueAt),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: a.isLocked ? AppTheme.crimson : AppTheme.amber,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            a.title,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                          ),
                          if (a.description.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(a.description, style: const TextStyle(fontSize: 13, color: AppTheme.muted)),
                          ],
                          if (a.myScore != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Nilai: ${a.myScore!.toStringAsFixed(0)}${a.myFeedback != null ? ' • Feedback: ${a.myFeedback}' : ''}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppTheme.emerald,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerRight,
                            child: ElevatedButton(
                              onPressed: a.isLocked ? null : () => _openSubmitDialog(context, a),
                              child: Text(
                                a.isLocked
                                    ? 'Terkunci'
                                    : (a.isSubmitted ? 'Ganti Jawaban' : 'Unggah Jawaban'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openSubmitDialog(BuildContext context, StudentAssignment a) async {
    final ctrl = TextEditingController(text: a.myAnswer ?? '');
    String? pickedFileName = a.myAttachmentUrl;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text('Kumpul • ${a.title}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: ctrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Jawaban Tugas',
                  hintText: 'Tulis jawaban...',
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final res = await FilePicker.pickFiles();
                  if (res != null && res.isNotEmpty) {
                    setModalState(() => pickedFileName = res.first.name);
                  }
                },
                icon: const Icon(Icons.upload_file),
                label: Text(pickedFileName ?? 'Pilih Foto / PDF (Opsional)'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            ElevatedButton(
              onPressed: () async {
                if (ctrl.text.trim().isEmpty && pickedFileName == null) return;
                await widget.service.submitAssignment(
                  assignment: a,
                  answerText: ctrl.text.trim().isEmpty ? (pickedFileName ?? '') : ctrl.text,
                  attachmentUrl: pickedFileName,
                );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Kirim'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChipBtn extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _FilterChipBtn(this.label, this.selected, this.onTap);

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: AppTheme.royalBlue,
      labelStyle: TextStyle(
        color: selected ? Colors.white : AppTheme.ink,
        fontWeight: FontWeight.w600,
        fontSize: 12,
      ),
    );
  }
}

class StudentGradesPage extends StatelessWidget {
  final StudentService service;
  const StudentGradesPage({super.key, required this.service});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nilai Siswa')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          if (service.grades.isEmpty)
            const Text('Belum ada nilai yang dirilis oleh guru.')
          else
            ...service.grades.map(
              (g) => Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(g.subject, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                          Text('${g.title} • ${g.teacherName}', style: const TextStyle(fontSize: 12, color: AppTheme.muted)),
                        ],
                      ),
                    ),
                    Text(
                      g.score.toStringAsFixed(0),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.royalBlue),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class StudentAttendancePage extends StatelessWidget {
  final StudentService service;
  const StudentAttendancePage({super.key, required this.service});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Kehadiranku')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          if (service.attendance.isEmpty)
            const Text('Belum ada riwayat kehadiran.')
          else
            ...service.attendance.map(
              (r) => Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(DateFormat('dd MMM yyyy, HH:mm').format(r.scannedAt), style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      r.status.toUpperCase(),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: r.status == 'hadir' ? AppTheme.emerald : AppTheme.amber,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class StudentCalendarPage extends StatelessWidget {
  final StudentService service;
  const StudentCalendarPage({super.key, required this.service});

  static const _days = {
    1: 'Senin',
    2: 'Selasa',
    3: 'Rabu',
    4: 'Kamis',
    5: 'Jumat',
    6: 'Sabtu',
    7: 'Minggu',
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Kalender & Jadwal')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          if (service.examAgendas.isNotEmpty) ...[
            const Text('Agenda Ujian Kelas', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 8),
            ...service.examAgendas.map(
              (ex) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.amber),
                ),
                child: Text('${ex['note_date']} • ${ex['title']}', style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(height: 16),
          ],
          const Text('Jadwal Pelajaran', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(height: 8),
          if (service.schedules.isEmpty)
            const Text('Belum ada jadwal pelajaran.')
          else
            ...service.schedules.map(
              (s) => Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Row(
                  children: [
                    Text(
                      '${_days[s.dayOfWeek] ?? '-'}\n${s.startTime}-${s.endTime}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.royalBlue),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.subject, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('${s.teacherName} • ${s.room}', style: const TextStyle(fontSize: 12, color: AppTheme.muted)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class StudentAnnouncementsPage extends StatelessWidget {
  final StudentService service;
  const StudentAnnouncementsPage({super.key, required this.service});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pengumuman')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          if (service.announcements.isEmpty)
            const Text('Belum ada pengumuman.')
          else
            ...service.announcements.map(
              (a) => Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    const SizedBox(height: 6),
                    Text(a.body, style: const TextStyle(color: AppTheme.muted)),
                    const SizedBox(height: 6),
                    Text('${a.authorName} • ${DateFormat('dd MMM yyyy').format(a.publishedAt)}', style: const TextStyle(fontSize: 11.5, color: AppTheme.royalBlue)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
