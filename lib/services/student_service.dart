import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/student_models.dart';

class StudentService extends ChangeNotifier {
  static const _sessionStudentIdKey = 'portal_siswa_student_id';

  bool isLoading = false;
  String? errorMessage;

  StudentProfile? student;
  bool isHolidayToday = false;
  List<StudentAssignment> assignments = [];
  List<StudentGrade> grades = [];
  List<StudentSchedule> schedules = [];
  List<StudentAnnouncement> announcements = [];
  List<StudentAttendance> attendance = [];
  List<Map<String, dynamic>> examAgendas = [];

  Timer? _autoRefreshTimer;
  SupabaseClient get _client => Supabase.instance.client;

  bool get hasAttendedToday {
    final now = DateTime.now();
    return attendance.any((a) =>
        a.scannedAt.year == now.year &&
        a.scannedAt.month == now.month &&
        a.scannedAt.day == now.day);
  }

  StudentAttendance? get todayAttendance {
    final now = DateTime.now();
    for (final a in attendance) {
      if (a.scannedAt.year == now.year &&
          a.scannedAt.month == now.month &&
          a.scannedAt.day == now.day) {
        return a;
      }
    }
    return null;
  }

  /// QR dinamis 5 detik siswa: v1|<student_id>|<nisn>|<bucket_5s>|<hmac_sha256_hex>
  String generateStudentQrPayload({DateTime? now}) {
    final s = student!;
    final utcNow = (now ?? DateTime.now()).toUtc();
    final bucket = utcNow.millisecondsSinceEpoch ~/ 5000;
    final msg = '${s.id}|${s.nisn}|$bucket';
    final sig = Hmac(sha256, utf8.encode(s.qrSecret))
        .convert(utf8.encode(msg))
        .toString();
    return 'v1|${s.id}|${s.nisn}|$bucket|$sig';
  }

  Future<void> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final savedId = prefs.getString(_sessionStudentIdKey);
    if (savedId == null || savedId.isEmpty) return;

    try {
      await _loadStudentAndData(savedId);
      _startAutoRefresh();
    } catch (_) {}
    notifyListeners();
  }

  Future<bool> loginWithNisnAndPin({
    required String nisn,
    required String pin,
  }) async {
    isLoading = true;
    errorMessage = null;
    notifyListeners();

    try {
      final res = await _client.rpc(
        'verify_student_login',
        params: {'p_nisn': nisn.trim(), 'p_pin': pin.trim()},
      );

      final map = Map<String, dynamic>.from(res as Map);
      if (map['ok'] != true) {
        errorMessage = (map['message'] ?? 'NISN atau PIN salah.') as String;
        isLoading = false;
        notifyListeners();
        return false;
      }

      student = StudentProfile.fromJson(
        Map<String, dynamic>.from(map['student'] as Map),
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sessionStudentIdKey, student!.id);

      await _loadAcademicData(student!);
      _startAutoRefresh();

      isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      errorMessage = 'Gagal login ke Supabase: $e';
      isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> refreshAll() async {
    final s = student;
    if (s == null) return;
    try {
      await _loadStudentAndData(s.id);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _loadStudentAndData(String studentId) async {
    final row = await _client
        .from('students')
        .select(
          'id, nisn, full_name, class_id, photo_url, qr_secret, is_active, '
          'classes(id, name, grade_level, teachers(full_name))',
        )
        .eq('id', studentId)
        .maybeSingle();

    if (row == null) {
      await logout();
      return;
    }

    student = StudentProfile.fromJson(Map<String, dynamic>.from(row));
    await _loadAcademicData(student!);
  }

  Future<void> _loadAcademicData(StudentProfile s) async {
    await Future.wait([
      _loadHolidayStatus(),
      _loadAssignments(s),
      _loadGrades(s.id),
      _loadSchedules(s.classId),
      _loadAnnouncements(s.classId),
      _loadAttendance(s.id),
      _loadExamAgendas(s.classId),
    ]);
  }

  Future<void> _loadHolidayStatus() async {
    final now = DateTime.now();
    final today =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final row = await _client
        .from('holidays')
        .select('id')
        .eq('holiday_date', today)
        .maybeSingle();
    isHolidayToday = row != null;
  }

  Future<void> _loadExamAgendas(String? classId) async {
    if (classId == null) {
      examAgendas = [];
      return;
    }
    final rows = await _client
        .from('teacher_notes')
        .select('id, note_date, note_time, title, content')
        .eq('class_id', classId)
        .eq('is_exam_agenda', true)
        .order('note_date', ascending: true);
    examAgendas = (rows as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<void> _loadAssignments(StudentProfile s) async {
    if (s.classId == null) {
      assignments = [];
      return;
    }
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final rows = await _client
        .from('assignments')
        .select('id, subject, title, description, attachment_url, release_at, due_at, allow_late, teachers(full_name)')
        .eq('class_id', s.classId!)
        .lte('release_at', nowIso)
        .order('due_at', ascending: true);

    final subRows = await _client
        .from('assignment_submissions')
        .select('assignment_id, answer_text, attachment_url, is_late, score, feedback')
        .eq('student_id', s.id);

    final subMap = <String, Map<String, dynamic>>{};
    for (final r in (subRows as List)) {
      final m = Map<String, dynamic>.from(r as Map);
      subMap[m['assignment_id'] as String] = m;
    }

    assignments = (rows as List).map((e) {
      final m = Map<String, dynamic>.from(e as Map);
      final t = m['teachers'] as Map<String, dynamic>?;
      final sub = subMap[m['id']];
      return StudentAssignment(
        id: m['id'] as String,
        subject: (m['subject'] ?? '') as String,
        title: (m['title'] ?? '') as String,
        description: (m['description'] ?? '') as String,
        attachmentUrl: m['attachment_url'] as String?,
        releaseAt: m['release_at'] != null
            ? DateTime.parse(m['release_at'].toString()).toLocal()
            : DateTime.now(),
        dueAt: DateTime.parse(m['due_at'].toString()).toLocal(),
        allowLate: (m['allow_late'] ?? false) as bool,
        teacherName: (t?['full_name'] ?? 'Guru') as String,
        myAnswer: sub?['answer_text'] as String?,
        myAttachmentUrl: sub?['attachment_url'] as String?,
        myIsLate: (sub?['is_late'] ?? false) as bool,
        myScore: sub?['score'] != null ? (sub!['score'] as num).toDouble() : null,
        myFeedback: sub?['feedback'] as String?,
      );
    }).toList();
  }

  Future<void> _loadGrades(String studentId) async {
    final rows = await _client
        .from('grades')
        .select('id, subject, title, score, semester, teachers(full_name)')
        .eq('student_id', studentId)
        .eq('is_released', true)
        .order('graded_at', ascending: false);

    grades = (rows as List)
        .map((e) => StudentGrade.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> _loadSchedules(String? classId) async {
    if (classId == null) {
      schedules = [];
      return;
    }
    final rows = await _client
        .from('schedules')
        .select('id, subject, day_of_week, start_time, end_time, room, teachers(full_name)')
        .eq('class_id', classId)
        .order('day_of_week', ascending: true)
        .order('start_time', ascending: true);

    schedules = (rows as List)
        .map((e) => StudentSchedule.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> _loadAnnouncements(String? classId) async {
    var q = _client
        .from('announcements')
        .select('id, title, body, published_at, teachers(full_name)');
    if (classId != null) {
      q = q.or('target_class_id.is.null,target_class_id.eq.$classId');
    } else {
      q = q.isFilter('target_class_id', null);
    }
    final rows = await q.order('published_at', ascending: false).limit(15);
    announcements = (rows as List)
        .map((e) => StudentAnnouncement.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> _loadAttendance(String studentId) async {
    final rows = await _client
        .from('attendance_records')
        .select('id, status, notes, scanned_at')
        .eq('student_id', studentId)
        .order('scanned_at', ascending: false)
        .limit(40);

    attendance = (rows as List)
        .map((e) => StudentAttendance.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<Map<String, dynamic>> scanKioskQr(String qrPayload) async {
    final s = student;
    if (s == null) return {'ok': false, 'message': 'Belum login.'};
    final res = await _client.rpc('verify_kiosk_qr_scan', params: {
      'p_payload': qrPayload.trim(),
      'p_actor_type': 'student',
      'p_actor_id': s.id,
    });
    await refreshAll();
    return Map<String, dynamic>.from(res as Map);
  }

  Future<void> submitAssignment({
    required StudentAssignment assignment,
    required String answerText,
    String? attachmentUrl,
  }) async {
    final s = student;
    if (s == null) return;
    if (assignment.isLocked) {
      throw Exception('Tugas sudah terkunci.');
    }
    final isLate = DateTime.now().isAfter(assignment.dueAt);
    await _client.from('assignment_submissions').upsert(
      {
        'assignment_id': assignment.id,
        'student_id': s.id,
        'answer_text': answerText.trim(),
        'attachment_url': attachmentUrl ?? assignment.myAttachmentUrl,
        'is_late': isLate,
        'submitted_at': DateTime.now().toUtc().toIso8601String(),
      },
      onConflict: 'assignment_id,student_id',
    );
    await refreshAll();
  }

  void _startAutoRefresh() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (student != null) refreshAll();
    });
  }

  Future<void> logout() async {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
    student = null;
    assignments = [];
    grades = [];
    schedules = [];
    announcements = [];
    attendance = [];

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionStudentIdKey);
    notifyListeners();
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    super.dispose();
  }
}
