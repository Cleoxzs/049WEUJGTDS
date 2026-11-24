-- ============================================================================
-- PORTAL GURU - SUPABASE DATABASE SCHEMA (TERINTEGRASI DENGAN PORTAL SISWA)
-- ============================================================================
-- Jalankan script ini di Supabase Dashboard -> SQL Editor.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 1. Tabel Guru
CREATE TABLE IF NOT EXISTS public.teachers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nip TEXT UNIQUE NOT NULL, -- NIY / NUPTK / NIP
  pin_hash TEXT NOT NULL DEFAULT crypt('123456', gen_salt('bf')),
  full_name TEXT NOT NULL,
  subject TEXT NOT NULL,
  phone TEXT,
  photo_url TEXT,
  qr_secret TEXT NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex'),
  today_status TEXT NOT NULL DEFAULT 'belum_absen' CHECK (today_status IN ('masuk', 'belum_absen', 'libur')),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Pastikan kolom baru ada jika tabel teachers sudah dibuat sebelumnya
ALTER TABLE public.teachers ADD COLUMN IF NOT EXISTS pin_hash TEXT NOT NULL DEFAULT crypt('123456', gen_salt('bf'));
ALTER TABLE public.teachers ADD COLUMN IF NOT EXISTS qr_secret TEXT NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex');
ALTER TABLE public.teachers ADD COLUMN IF NOT EXISTS today_status TEXT NOT NULL DEFAULT 'belum_absen';

-- 2. Tabel Kelas
CREATE TABLE IF NOT EXISTS public.classes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT UNIQUE NOT NULL,
  grade_level TEXT NOT NULL,
  homeroom_teacher_id UUID REFERENCES public.teachers(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 3. Tabel Siswa
CREATE TABLE IF NOT EXISTS public.students (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nisn TEXT UNIQUE NOT NULL,
  pin_hash TEXT NOT NULL,
  full_name TEXT NOT NULL,
  class_id UUID REFERENCES public.classes(id) ON DELETE SET NULL,
  photo_url TEXT,
  qr_secret TEXT NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex'),
  is_active BOOLEAN NOT NULL DEFAULT true,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 4. Tabel Riwayat Absensi (Anti-Replay dengan UNIQUE(student_id, qr_bucket))
CREATE TABLE IF NOT EXISTS public.attendance_records (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id UUID NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  scanned_by_teacher_id UUID REFERENCES public.teachers(id) ON DELETE SET NULL,
  qr_bucket BIGINT NOT NULL,
  qr_token TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'hadir' CHECK (status IN ('hadir', 'terlambat', 'izin', 'sakit', 'alpa')),
  notes TEXT,
  scanned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (student_id, qr_bucket)
);

-- 5. Tabel Jadwal Pelajaran
CREATE TABLE IF NOT EXISTS public.schedules (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  class_id UUID NOT NULL REFERENCES public.classes(id) ON DELETE CASCADE,
  teacher_id UUID REFERENCES public.teachers(id) ON DELETE SET NULL,
  subject TEXT NOT NULL,
  day_of_week SMALLINT NOT NULL CHECK (day_of_week BETWEEN 1 AND 7),
  start_time TIME NOT NULL,
  end_time TIME NOT NULL,
  room TEXT,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 6. Tabel Tugas (dengan file lampiran, jadwal release_at, dan auto-lock due_at)
CREATE TABLE IF NOT EXISTS public.assignments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  class_id UUID NOT NULL REFERENCES public.classes(id) ON DELETE CASCADE,
  teacher_id UUID REFERENCES public.teachers(id) ON DELETE SET NULL,
  subject TEXT NOT NULL,
  title TEXT NOT NULL,
  description TEXT,
  attachment_url TEXT,
  release_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  due_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE public.assignments ADD COLUMN IF NOT EXISTS attachment_url TEXT;
ALTER TABLE public.assignments ADD COLUMN IF NOT EXISTS release_at TIMESTAMPTZ NOT NULL DEFAULT now();

-- 6b. Tabel Absensi Harian Guru (di-scan di Kantor Guru)
CREATE TABLE IF NOT EXISTS public.teacher_attendance_records (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  teacher_id UUID NOT NULL REFERENCES public.teachers(id) ON DELETE CASCADE,
  qr_bucket BIGINT NOT NULL,
  qr_token TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'masuk',
  scanned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (teacher_id, qr_bucket)
);

-- 7. Tabel Pengumpulan Jawaban Tugas Murid
CREATE TABLE IF NOT EXISTS public.assignment_submissions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  assignment_id UUID NOT NULL REFERENCES public.assignments(id) ON DELETE CASCADE,
  student_id UUID NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  answer_text TEXT,
  attachment_url TEXT,
  score NUMERIC(5,2) CHECK (score >= 0 AND score <= 100),
  feedback TEXT,
  submitted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  graded_at TIMESTAMPTZ,
  UNIQUE (assignment_id, student_id)
);

-- 8. Tabel Nilai per Mata Pelajaran (dengan tombol Release Nilai)
CREATE TABLE IF NOT EXISTS public.grades (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id UUID NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  teacher_id UUID REFERENCES public.teachers(id) ON DELETE SET NULL,
  subject TEXT NOT NULL,
  title TEXT NOT NULL,
  score NUMERIC(5,2) NOT NULL CHECK (score >= 0 AND score <= 100),
  semester TEXT NOT NULL DEFAULT 'Ganjil 2026/2027',
  is_released BOOLEAN NOT NULL DEFAULT false,
  graded_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE public.grades ADD COLUMN IF NOT EXISTS is_released BOOLEAN NOT NULL DEFAULT false;

-- 9. Tabel Pengumuman
CREATE TABLE IF NOT EXISTS public.announcements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  author_teacher_id UUID REFERENCES public.teachers(id) ON DELETE SET NULL,
  target_class_id UUID REFERENCES public.classes(id) ON DELETE CASCADE,
  published_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 10. Tabel Catatan Pribadi Guru (Calendar Pengingat)
CREATE TABLE IF NOT EXISTS public.teacher_notes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  teacher_id UUID NOT NULL REFERENCES public.teachers(id) ON DELETE CASCADE,
  note_date DATE NOT NULL,
  title TEXT NOT NULL,
  content TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ============================================================================
-- RPC 1: VERIFIKASI LOGIN GURU (NIP/NIY/NUPTK + PIN)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.verify_teacher_login(p_nip TEXT, p_pin TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_teacher RECORD;
  v_homeroom_class_id UUID;
  v_homeroom_class_name TEXT;
BEGIN
  SELECT
    t.id,
    t.nip,
    t.full_name,
    t.subject,
    t.phone,
    t.photo_url,
    t.qr_secret,
    t.today_status,
    t.updated_at
  INTO v_teacher
  FROM public.teachers t
  WHERE t.nip = trim(p_nip)
    AND t.pin_hash = crypt(p_pin, t.pin_hash);

  IF NOT FOUND THEN
    RETURN jsonb_build_object(
      'ok', false,
      'message', 'NIP/NIY/NUPTK atau PIN tidak valid.'
    );
  END IF;

  SELECT c.id, c.name
  INTO v_homeroom_class_id, v_homeroom_class_name
  FROM public.classes c
  WHERE c.homeroom_teacher_id = v_teacher.id
  LIMIT 1;

  RETURN jsonb_build_object(
    'ok', true,
    'teacher', to_jsonb(v_teacher) || jsonb_build_object(
      'homeroom_class_id', v_homeroom_class_id,
      'homeroom_class_name', v_homeroom_class_name
    )
  );
END;
$$;

-- ============================================================================
-- RPC 2: VERIFIKASI LOGIN SISWA (NISN + PIN)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.verify_student_login(p_nisn TEXT, p_pin TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_student RECORD;
BEGIN
  SELECT
    s.id, s.nisn, s.full_name, s.class_id, s.photo_url, s.qr_secret,
    s.is_active, s.updated_at, c.name AS class_name, c.grade_level,
    t.id AS homeroom_teacher_id, t.full_name AS homeroom_teacher_name,
    t.photo_url AS homeroom_teacher_photo
  INTO v_student
  FROM public.students s
  LEFT JOIN public.classes c ON c.id = s.class_id
  LEFT JOIN public.teachers t ON t.id = c.homeroom_teacher_id
  WHERE s.nisn = trim(p_nisn)
    AND s.is_active = true
    AND s.pin_hash = crypt(p_pin, s.pin_hash);

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'message', 'NISN atau PIN tidak valid, atau akun nonaktif.');
  END IF;

  RETURN jsonb_build_object('ok', true, 'student', to_jsonb(v_student));
END;
$$;

-- ============================================================================
-- RPC 3: VERIFIKASI QR ABSENSI DINAMIS 5 DETIK (DIPANGGIL SCANNER GURU)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.verify_qr_attendance(
  p_payload TEXT,
  p_teacher_id UUID DEFAULT NULL,
  p_status TEXT DEFAULT 'hadir'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_parts TEXT[];
  v_student_id UUID;
  v_nisn TEXT;
  v_bucket BIGINT;
  v_sig TEXT;
  v_now_bucket BIGINT;
  v_secret TEXT;
  v_expected_sig TEXT;
  v_record_id UUID;
  v_student_name TEXT;
BEGIN
  v_parts := string_to_array(trim(p_payload), '|');
  IF array_length(v_parts, 1) <> 5 OR v_parts[1] <> 'v1' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORMAT_INVALID', 'message', 'Format QR tidak dikenali.');
  END IF;

  v_student_id := v_parts[2]::UUID;
  v_nisn := v_parts[3];
  v_bucket := v_parts[4]::BIGINT;
  v_sig := v_parts[5];

  v_now_bucket := floor(extract(epoch FROM clock_timestamp()) * 1000 / 5000)::BIGINT;
  IF abs(v_now_bucket - v_bucket) > 1 THEN
    RETURN jsonb_build_object(
      'ok', false,
      'reason', 'QR_EXPIRED',
      'message', 'QR sudah kedaluwarsa (lebih dari 5 detik). Minta siswa tunjukkan QR terbaru.'
    );
  END IF;

  SELECT qr_secret, full_name INTO v_secret, v_student_name
  FROM public.students
  WHERE id = v_student_id AND nisn = v_nisn AND is_active = true;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'STUDENT_NOT_FOUND', 'message', 'Data siswa tidak ditemukan.');
  END IF;

  v_expected_sig := encode(
    hmac(v_student_id::TEXT || '|' || v_nisn || '|' || v_bucket::TEXT, v_secret, 'sha256'),
    'hex'
  );

  IF v_sig <> v_expected_sig THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SIGNATURE_MISMATCH', 'message', 'Tanda tangan QR tidak valid.');
  END IF;

  INSERT INTO public.attendance_records (
    student_id, scanned_by_teacher_id, qr_bucket, qr_token, status
  ) VALUES (
    v_student_id, p_teacher_id, v_bucket, v_sig, p_status
  )
  ON CONFLICT (student_id, qr_bucket) DO NOTHING
  RETURNING id INTO v_record_id;

  IF v_record_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_SCANNED', 'message', 'QR pada interval ini sudah digunakan.');
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'record_id', v_record_id,
    'student_id', v_student_id,
    'student_name', v_student_name,
    'nisn', v_nisn,
    'status', p_status,
    'scanned_at', now()
  );
END;
$$;

-- ============================================================================
-- RPC 4: VERIFIKASI QR ABSENSI HARIAN GURU (SCAN DI KANTOR GURU)
-- Format payload: t1|<teacher_id>|<nip>|<bucket_5s>|<hmac_sha256_hex>
-- ============================================================================
CREATE OR REPLACE FUNCTION public.verify_teacher_qr_attendance(p_payload TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_parts TEXT[];
  v_teacher_id UUID;
  v_nip TEXT;
  v_bucket BIGINT;
  v_sig TEXT;
  v_now_bucket BIGINT;
  v_secret TEXT;
  v_expected_sig TEXT;
  v_record_id UUID;
  v_teacher_name TEXT;
BEGIN
  v_parts := string_to_array(trim(p_payload), '|');
  IF array_length(v_parts, 1) <> 5 OR v_parts[1] <> 't1' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORMAT_INVALID', 'message', 'Format QR guru tidak dikenali.');
  END IF;

  v_teacher_id := v_parts[2]::UUID;
  v_nip := v_parts[3];
  v_bucket := v_parts[4]::BIGINT;
  v_sig := v_parts[5];

  v_now_bucket := floor(extract(epoch FROM clock_timestamp()) * 1000 / 5000)::BIGINT;
  IF abs(v_now_bucket - v_bucket) > 1 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'QR_EXPIRED', 'message', 'QR guru sudah kedaluwarsa (lebih dari 5 detik).');
  END IF;

  SELECT qr_secret, full_name INTO v_secret, v_teacher_name
  FROM public.teachers
  WHERE id = v_teacher_id AND nip = v_nip;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'TEACHER_NOT_FOUND', 'message', 'Data guru tidak ditemukan.');
  END IF;

  v_expected_sig := encode(
    hmac(v_teacher_id::TEXT || '|' || v_nip || '|' || v_bucket::TEXT, v_secret, 'sha256'),
    'hex'
  );

  IF v_sig <> v_expected_sig THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SIGNATURE_MISMATCH', 'message', 'Tanda tangan QR guru tidak valid.');
  END IF;

  INSERT INTO public.teacher_attendance_records (teacher_id, qr_bucket, qr_token, status)
  VALUES (v_teacher_id, v_bucket, v_sig, 'masuk')
  ON CONFLICT (teacher_id, qr_bucket) DO NOTHING
  RETURNING id INTO v_record_id;

  IF v_record_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_SCANNED', 'message', 'QR pada interval ini sudah digunakan.');
  END IF;

  UPDATE public.teachers SET today_status = 'masuk' WHERE id = v_teacher_id;

  RETURN jsonb_build_object(
    'ok', true,
    'record_id', v_record_id,
    'teacher_id', v_teacher_id,
    'teacher_name', v_teacher_name,
    'status', 'masuk',
    'scanned_at', now()
  );
END;
$$;

-- ============================================================================
-- RPC 5 & 6: STAFF WEB DASHBOARD UPSERT SISWA & GURU (HASH PIN OTOMATIS)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.staff_upsert_student(
  p_nisn TEXT,
  p_full_name TEXT,
  p_class_name TEXT,
  p_pin TEXT DEFAULT '123456',
  p_photo_url TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_class_id UUID;
  v_grade TEXT;
  v_student_id UUID;
  v_clean_class TEXT;
BEGIN
  v_clean_class := trim(coalesce(p_class_name, ''));
  IF v_clean_class <> '' THEN
    SELECT id INTO v_class_id FROM public.classes WHERE lower(name) = lower(v_clean_class) LIMIT 1;
    IF v_class_id IS NULL THEN
      v_grade := split_part(v_clean_class, ' ', 1);
      IF v_grade = '' THEN v_grade := '-'; END IF;
      INSERT INTO public.classes (name, grade_level)
      VALUES (v_clean_class, v_grade)
      RETURNING id INTO v_class_id;
    END IF;
  END IF;

  INSERT INTO public.students (nisn, pin_hash, full_name, class_id, photo_url, is_active)
  VALUES (
    trim(p_nisn),
    crypt(coalesce(nullif(trim(p_pin), ''), '123456'), gen_salt('bf')),
    trim(p_full_name),
    v_class_id,
    nullif(trim(coalesce(p_photo_url, '')), ''),
    true
  )
  ON CONFLICT (nisn) DO UPDATE SET
    full_name = EXCLUDED.full_name,
    class_id = COALESCE(EXCLUDED.class_id, public.students.class_id),
    photo_url = COALESCE(EXCLUDED.photo_url, public.students.photo_url),
    pin_hash = CASE
      WHEN nullif(trim(coalesce(p_pin, '')), '') IS NOT NULL
      THEN crypt(trim(p_pin), gen_salt('bf'))
      ELSE public.students.pin_hash
    END,
    is_active = true
  RETURNING id INTO v_student_id;

  RETURN jsonb_build_object('ok', true, 'student_id', v_student_id, 'class_id', v_class_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_upsert_teacher(
  p_nip TEXT,
  p_full_name TEXT,
  p_subject TEXT,
  p_phone TEXT DEFAULT NULL,
  p_pin TEXT DEFAULT '123456',
  p_photo_url TEXT DEFAULT NULL,
  p_homeroom_class_name TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_teacher_id UUID;
  v_class_id UUID;
  v_clean_class TEXT;
  v_grade TEXT;
BEGIN
  INSERT INTO public.teachers (nip, pin_hash, full_name, subject, phone, photo_url)
  VALUES (
    trim(p_nip),
    crypt(coalesce(nullif(trim(p_pin), ''), '123456'), gen_salt('bf')),
    trim(p_full_name),
    trim(coalesce(nullif(p_subject, ''), 'Umum')),
    nullif(trim(coalesce(p_phone, '')), ''),
    nullif(trim(coalesce(p_photo_url, '')), '')
  )
  ON CONFLICT (nip) DO UPDATE SET
    full_name = EXCLUDED.full_name,
    subject = EXCLUDED.subject,
    phone = COALESCE(EXCLUDED.phone, public.teachers.phone),
    photo_url = COALESCE(EXCLUDED.photo_url, public.teachers.photo_url),
    pin_hash = CASE
      WHEN nullif(trim(coalesce(p_pin, '')), '') IS NOT NULL
      THEN crypt(trim(p_pin), gen_salt('bf'))
      ELSE public.teachers.pin_hash
    END
  RETURNING id INTO v_teacher_id;

  v_clean_class := trim(coalesce(p_homeroom_class_name, ''));
  IF v_clean_class <> '' THEN
    SELECT id INTO v_class_id FROM public.classes WHERE lower(name) = lower(v_clean_class) LIMIT 1;
    IF v_class_id IS NULL THEN
      v_grade := split_part(v_clean_class, ' ', 1);
      IF v_grade = '' THEN v_grade := '-'; END IF;
      INSERT INTO public.classes (name, grade_level, homeroom_teacher_id)
      VALUES (v_clean_class, v_grade, v_teacher_id)
      RETURNING id INTO v_class_id;
    ELSE
      UPDATE public.classes SET homeroom_teacher_id = v_teacher_id WHERE id = v_class_id;
    END IF;
  END IF;

  RETURN jsonb_build_object('ok', true, 'teacher_id', v_teacher_id);
END;
$$;

-- ============================================================================
-- GRANTS & RLS POLICIES
-- ============================================================================
GRANT USAGE ON SCHEMA public TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.teachers, public.classes, public.students,
  public.attendance_records, public.teacher_attendance_records, public.schedules, public.assignments,
  public.assignment_submissions, public.grades, public.announcements,
  public.teacher_notes TO anon, authenticated;

ALTER TABLE public.teachers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.classes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.students ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.schedules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assignment_submissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.grades ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.announcements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teacher_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teacher_attendance_records ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow all teacher_attendance" ON public.teacher_attendance_records;
CREATE POLICY "Allow all teacher_attendance" ON public.teacher_attendance_records FOR ALL USING (true) WITH CHECK (true);

DROP POLICY IF EXISTS "Allow all teachers" ON public.teachers;
CREATE POLICY "Allow all teachers" ON public.teachers FOR ALL USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS "Allow all classes" ON public.classes;
CREATE POLICY "Allow all classes" ON public.classes FOR ALL USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS "Allow all students" ON public.students;
CREATE POLICY "Allow all students" ON public.students FOR ALL USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS "Allow all attendance" ON public.attendance_records;
CREATE POLICY "Allow all attendance" ON public.attendance_records FOR ALL USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS "Allow all schedules" ON public.schedules;
CREATE POLICY "Allow all schedules" ON public.schedules FOR ALL USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS "Allow all assignments" ON public.assignments;
CREATE POLICY "Allow all assignments" ON public.assignments FOR ALL USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS "Allow all submissions" ON public.assignment_submissions;
CREATE POLICY "Allow all submissions" ON public.assignment_submissions FOR ALL USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS "Allow all grades" ON public.grades;
CREATE POLICY "Allow all grades" ON public.grades FOR ALL USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS "Allow all announcements" ON public.announcements;
CREATE POLICY "Allow all announcements" ON public.announcements FOR ALL USING (true) WITH CHECK (true);
DROP POLICY IF EXISTS "Allow all teacher_notes" ON public.teacher_notes;
CREATE POLICY "Allow all teacher_notes" ON public.teacher_notes FOR ALL USING (true) WITH CHECK (true);
