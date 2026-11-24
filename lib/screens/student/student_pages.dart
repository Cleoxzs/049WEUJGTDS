import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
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
  Timer? _timer;
  int _bucket = 0;

  @override
  void initState() {
    super.initState();
    _bucket = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 5000;
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      final b = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 5000;
      if (b != _bucket) setState(() => _bucket = b);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.service;
    final attended = service.hasAttendedToday;
    final todayRec = service.todayAttendance;

    return Scaffold(
      appBar: AppBar(title: const Text('QR Absensi')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppTheme.border),
            ),
            child: attended
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset(
                        'icon-app/Student-Gif Icon/approved.gif',
                        width: 120,
                        height: 120,
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Kamu sudah hadir hari ini',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (todayRec != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Pukul ${DateFormat('HH:mm:ss').format(todayRec.scannedAt)}',
                          style: const TextStyle(
                            color: AppTheme.emerald,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      QrImageView(
                        data: service.generateStudentQrPayload(),
                        version: QrVersions.auto,
                        size: 230,
                        gapless: false,
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Scan barcode ini ke barcode scanner',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.muted,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class StudentTasksPage extends StatelessWidget {
  final StudentService service;
  const StudentTasksPage({super.key, required this.service});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Tugas Kelas')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          if (service.assignments.isEmpty)
            const Text('Belum ada tugas yang dirilis.')
          else
            ...service.assignments.map((a) {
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
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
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
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    if (a.description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        a.description,
                        style: const TextStyle(fontSize: 13, color: AppTheme.muted),
                      ),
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
                        onPressed: a.isLocked
                            ? null
                            : () => _openSubmitDialog(context, a),
                        child: Text(
                          a.isLocked
                              ? 'Batas Waktu Habis'
                              : (a.isSubmitted ? 'Edit Jawaban' : 'Kumpulkan Jawaban'),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Future<void> _openSubmitDialog(
    BuildContext context,
    StudentAssignment a,
  ) async {
    final ctrl = TextEditingController(text: a.myAnswer ?? '');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Kumpul • ${a.title}'),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Jawaban Tugas',
            hintText: 'Tulis jawaban atau tautan tugas...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (ctrl.text.trim().isEmpty) return;
              await service.submitAssignment(
                assignment: a,
                answerText: ctrl.text,
              );
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Kirim'),
          ),
        ],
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
                          Text(
                            g.subject,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
                          ),
                          Text(
                            '${g.title} • ${g.teacherName}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      g.score.toStringAsFixed(0),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.royalBlue,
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
                    Text(
                      DateFormat('dd MMM yyyy, HH:mm').format(r.scannedAt),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      r.status.toUpperCase(),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: r.status == 'hadir'
                            ? AppTheme.emerald
                            : AppTheme.amber,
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
      appBar: AppBar(title: const Text('Jadwal Pelajaran')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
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
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.royalBlue,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.subject,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '${s.teacherName} • ${s.room}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.muted,
                            ),
                          ),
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
                    Text(
                      a.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(a.body, style: const TextStyle(color: AppTheme.muted)),
                    const SizedBox(height: 6),
                    Text(
                      '${a.authorName} • ${DateFormat('dd MMM yyyy').format(a.publishedAt)}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.royalBlue,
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
