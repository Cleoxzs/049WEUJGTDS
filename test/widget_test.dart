import 'package:flutter_test/flutter_test.dart';
import 'package:portal_siswa/models/teacher_models.dart';

void main() {
  group('Teacher business rules', () {
    test('TeacherAssignment auto-locks after dueAt', () {
      final past = TeacherAssignment(
        id: '1',
        classId: 'c1',
        className: 'XI IPA 1',
        subject: 'Matematika',
        title: 'Limit',
        description: '',
        releaseAt: DateTime.now().subtract(const Duration(days: 1)),
        dueAt: DateTime.now().subtract(const Duration(minutes: 5)),
      );
      final future = TeacherAssignment(
        id: '2',
        classId: 'c1',
        className: 'XI IPA 1',
        subject: 'Matematika',
        title: 'Matriks',
        description: '',
        releaseAt: DateTime.now().subtract(const Duration(hours: 1)),
        dueAt: DateTime.now().add(const Duration(hours: 5)),
      );

      expect(past.isLocked, true);
      expect(future.isLocked, false);
    });

    test('AttendanceLogItem locks correction after 7 days', () {
      final within7Days = AttendanceLogItem(
        id: 'a1',
        studentId: 's1',
        studentName: 'Nadia',
        studentNisn: '0081234567',
        status: 'sakit',
        scannedAt: DateTime.now().subtract(const Duration(days: 3)),
      );
      final over7Days = AttendanceLogItem(
        id: 'a2',
        studentId: 's1',
        studentName: 'Nadia',
        studentNisn: '0081234567',
        status: 'izin',
        scannedAt: DateTime.now().subtract(const Duration(days: 8)),
      );

      expect(within7Days.isLockedAfter7Days, false);
      expect(within7Days.canCorrectToHadir, true);
      expect(over7Days.isLockedAfter7Days, true);
      expect(over7Days.canCorrectToHadir, false);
    });
  });
}
