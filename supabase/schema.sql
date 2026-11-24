-- ============================================================================
-- PORTAL SEKOLAH - FULL PRODUCTION SCHEMA (ADMIN, LAYAR QR, GURU, MURID)
-- Jalankan di Supabase Dashboard -> SQL Editor.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- 1. Pengaturan Sekolah (Jam Absen, Hari Aktif, Ambang Rekap)
CREATE TABLE IF NOT EXISTS public.school_settings (
  id INTEGER PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  school_name TEXT NOT NULL DEFAULT 'SMA Negeri 1 Nusantara',
  attendance_open_time TIME NOT NULL DEFAULT '00:00',
  attendance_close_time TIME NOT NULL DEFAULT '23:59',
  active_days SMALLINT[] NOT NULL DEFAULT ARRAY[1,2,3,4,5]::SMALLINT[],
  yellow_threshold INTEGER NOT NULL DEFAULT 3,
  red_threshold INTEGER NOT NULL DEFAULT 6,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
INSERT INTO public.school_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

-- 2. Hari Libur
CREATE TABLE IF NOT EXISTS public.holidays (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  holiday_date DATE UNIQUE NOT NULL,
  description TEXT NOT NULL DEFAULT 'Hari Libur',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 3. Akun Admin
CREATE TABLE IF NOT EXISTS public.admins (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  username TEXT UNIQUE NOT NULL,
  pin_hash TEXT NOT NULL,
  full_name TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 4. Akun Layar QR (Kiosk PC)
CREATE TABLE IF NOT EXISTS public.kiosk_screens (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  username TEXT UNIQUE NOT NULL,
  pin_hash TEXT NOT NULL,
  label TEXT NOT NULL DEFAULT 'Layar Utama',
  qr_secret TEXT NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex'),
  is_active BOOLEAN NOT NULL DEFAULT true,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 5. Mata Pelajaran
CREATE TABLE IF NOT EXISTS public.subjects (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT UNIQUE NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 6. Tabel Guru
CREATE TABLE IF NOT EXISTS public.teachers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nip TEXT UNIQUE NOT NULL,
  pin_hash TEXT NOT NULL DEFAULT crypt('123456', gen_salt('bf')),
  full_name TEXT NOT NULL,
  subject TEXT NOT NULL,
  phone TEXT,
  photo_url TEXT,
  qr_secret TEXT NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex'),
  today_status TEXT NOT NULL DEFAULT 'belum_absen',
  is_active BOOLEAN NOT NULL DEFAULT true,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE public.teachers ADD COLUMN IF NOT EXISTS pin_hash TEXT NOT NULL DEFAULT crypt('123456', gen_salt('bf'));
ALTER TABLE public.teachers ADD COLUMN IF NOT EXISTS qr_secret TEXT NOT NULL DEFAULT encode(gen_random_bytes(32), 'hex');
ALTER TABLE public.teachers ADD COLUMN IF NOT EXISTS today_status TEXT NOT NULL DEFAULT 'belum_absen';
ALTER TABLE public.teachers ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT true;

-- 7. Tabel Kelas
CREATE TABLE IF NOT EXISTS public.classes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT UNIQUE NOT NULL,
  grade_level TEXT NOT NULL,
  homeroom_teacher_id UUID REFERENCES public.teachers(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 8. Tabel Siswa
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

-- 9. Tabel Riwayat Absensi Siswa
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

-- 10. Tabel Absensi Harian Guru
CREATE TABLE IF NOT EXISTS public.teacher_attendance_records (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  teacher_id UUID NOT NULL REFERENCES public.teachers(id) ON DELETE CASCADE,
  qr_bucket BIGINT NOT NULL,
  qr_token TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'masuk',
  scanned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (teacher_id, qr_bucket)
);

-- 11. Tabel Jadwal Pelajaran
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

-- 12. Tabel Tugas (allow_late: false = kunci otomatis, true = terima terlambat)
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
  allow_late BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE public.assignments ADD COLUMN IF NOT EXISTS attachment_url TEXT;
ALTER TABLE public.assignments ADD COLUMN IF NOT EXISTS release_at TIMESTAMPTZ NOT NULL DEFAULT now();
ALTER TABLE public.assignments ADD COLUMN IF NOT EXISTS allow_late BOOLEAN NOT NULL DEFAULT false;

-- 13. Tabel Pengumpulan Jawaban Murid
CREATE TABLE IF NOT EXISTS public.assignment_submissions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  assignment_id UUID NOT NULL REFERENCES public.assignments(id) ON DELETE CASCADE,
  student_id UUID NOT NULL REFERENCES public.students(id) ON DELETE CASCADE,
  answer_text TEXT,
  attachment_url TEXT,
  is_late BOOLEAN NOT NULL DEFAULT false,
  score NUMERIC(5,2) CHECK (score >= 0 AND score <= 100),
  feedback TEXT,
  submitted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  graded_at TIMESTAMPTZ,
  UNIQUE (assignment_id, student_id)
);
ALTER TABLE public.assignment_submissions ADD COLUMN IF NOT EXISTS is_late BOOLEAN NOT NULL DEFAULT false;

-- 14. Tabel Nilai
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

-- 15. Tabel Pengumuman
CREATE TABLE IF NOT EXISTS public.announcements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  author_teacher_id UUID REFERENCES public.teachers(id) ON DELETE SET NULL,
  target_class_id UUID REFERENCES public.classes(id) ON DELETE CASCADE,
  published_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 16. Catatan Pribadi & Agenda Ujian
CREATE TABLE IF NOT EXISTS public.teacher_notes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  teacher_id UUID REFERENCES public.teachers(id) ON DELETE CASCADE,
  student_id UUID REFERENCES public.students(id) ON DELETE CASCADE,
  class_id UUID REFERENCES public.classes(id) ON DELETE CASCADE,
  note_date DATE NOT NULL,
  note_time TIME,
  title TEXT NOT NULL,
  content TEXT,
  is_exam_agenda BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE public.teacher_notes ADD COLUMN IF NOT EXISTS student_id UUID REFERENCES public.students(id) ON DELETE CASCADE;
ALTER TABLE public.teacher_notes ADD COLUMN IF NOT EXISTS class_id UUID REFERENCES public.classes(id) ON DELETE CASCADE;
ALTER TABLE public.teacher_notes ADD COLUMN IF NOT EXISTS note_time TIME;
ALTER TABLE public.teacher_notes ADD COLUMN IF NOT EXISTS is_exam_agenda BOOLEAN NOT NULL DEFAULT false;

-- ============================================================================
-- RPCs: ADMIN & LAYAR QR
-- ============================================================================
CREATE OR REPLACE FUNCTION public.needs_first_admin()
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT NOT EXISTS (SELECT 1 FROM public.admins);
$$;

CREATE OR REPLACE FUNCTION public.create_first_admin(
  p_username TEXT,
  p_full_name TEXT,
  p_pin TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_id UUID;
BEGIN
  IF EXISTS (SELECT 1 FROM public.admins) THEN
    RETURN jsonb_build_object('ok', false, 'message', 'Admin sudah ada. Silakan login.');
  END IF;
  INSERT INTO public.admins (username, full_name, pin_hash)
  VALUES (trim(p_username), trim(p_full_name), crypt(p_pin, gen_salt('bf')))
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'admin', jsonb_build_object('id', v_id, 'username', trim(p_username), 'full_name', trim(p_full_name)));
END;
$$;

CREATE OR REPLACE FUNCTION public.verify_admin_or_kiosk_login(p_username TEXT, p_pin TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_admin RECORD;
  v_kiosk RECORD;
BEGIN
  SELECT id, username, full_name INTO v_admin
  FROM public.admins
  WHERE username = trim(p_username) AND pin_hash = crypt(p_pin, pin_hash);

  IF FOUND THEN
    RETURN jsonb_build_object('ok', true, 'role', 'admin', 'user', to_jsonb(v_admin));
  END IF;

  SELECT id, username, label, qr_secret, is_active INTO v_kiosk
  FROM public.kiosk_screens
  WHERE username = trim(p_username) AND is_active = true AND pin_hash = crypt(p_pin, pin_hash);

  IF FOUND THEN
    RETURN jsonb_build_object('ok', true, 'role', 'kiosk', 'user', to_jsonb(v_kiosk));
  END IF;

  RETURN jsonb_build_object('ok', false, 'message', 'Username atau PIN salah.');
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_create_kiosk(
  p_username TEXT,
  p_label TEXT,
  p_pin TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_id UUID;
BEGIN
  INSERT INTO public.kiosk_screens (username, label, pin_hash)
  VALUES (trim(p_username), trim(p_label), crypt(p_pin, gen_salt('bf')))
  ON CONFLICT (username) DO UPDATE SET
    label = EXCLUDED.label,
    pin_hash = crypt(p_pin, gen_salt('bf')),
    is_active = true
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('ok', true, 'id', v_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.staff_reset_pin(
  p_role TEXT,
  p_id UUID,
  p_new_pin TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  IF p_role = 'student' THEN
    UPDATE public.students SET pin_hash = crypt(p_new_pin, gen_salt('bf')) WHERE id = p_id;
  ELSIF p_role = 'teacher' THEN
    UPDATE public.teachers SET pin_hash = crypt(p_new_pin, gen_salt('bf')) WHERE id = p_id;
  ELSE
    RETURN jsonb_build_object('ok', false, 'message', 'Role tidak dikenal.');
  END IF;
  RETURN jsonb_build_object('ok', true);
END;
$$;

-- ============================================================================
-- RPCs: LOGIN GURU & SISWA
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
    t.id, t.nip, t.full_name, t.subject, t.phone, t.photo_url,
    t.qr_secret, t.today_status, t.is_active, t.updated_at
  INTO v_teacher
  FROM public.teachers t
  WHERE t.nip = trim(p_nip)
    AND t.is_active = true
    AND t.pin_hash = crypt(p_pin, t.pin_hash);

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'message', 'NIP/NIY/NUPTK atau PIN salah, atau akun nonaktif.');
  END IF;

  SELECT c.id, c.name INTO v_homeroom_class_id, v_homeroom_class_name
  FROM public.classes c WHERE c.homeroom_teacher_id = v_teacher.id LIMIT 1;

  RETURN jsonb_build_object(
    'ok', true,
    'teacher', to_jsonb(v_teacher) || jsonb_build_object(
      'homeroom_class_id', v_homeroom_class_id,
      'homeroom_class_name', v_homeroom_class_name
    )
  );
END;
$$;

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
    RETURN jsonb_build_object('ok', false, 'message', 'NISN atau PIN salah, atau akun dinonaktifkan.');
  END IF;

  RETURN jsonb_build_object('ok', true, 'student', to_jsonb(v_student));
END;
$$;

-- ============================================================================
-- RPC: SCAN QR LAYAR PC OLEH HP MURID / GURU
-- Format QR Layar PC: k1|<kiosk_id>|<bucket_5s>|<hmac_sha256_hex>
-- ============================================================================
CREATE OR REPLACE FUNCTION public.verify_kiosk_qr_scan(
  p_payload TEXT,
  p_actor_type TEXT, -- 'student' | 'teacher'
  p_actor_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_parts TEXT[];
  v_kiosk_id UUID;
  v_bucket BIGINT;
  v_sig TEXT;
  v_now_bucket BIGINT;
  v_secret TEXT;
  v_expected_sig TEXT;
  v_settings RECORD;
  v_local_now TIMESTAMPTZ;
  v_local_date DATE;
  v_local_time TIME;
  v_dow SMALLINT;
  v_record_id UUID;
BEGIN
  v_local_now := clock_timestamp() AT TIME ZONE 'Asia/Jakarta';
  v_local_date := v_local_now::DATE;
  v_local_time := v_local_now::TIME;
  v_dow := EXTRACT(ISODOW FROM v_local_now)::SMALLINT;

  -- 1. Cek hari libur
  IF EXISTS (SELECT 1 FROM public.holidays WHERE holiday_date = v_local_date) THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'HOLIDAY', 'message', 'Hari ini Libur. Absensi QR ditutup.');
  END IF;

  -- 2. Cek pengaturan jam buka/tutup & hari aktif
  SELECT * INTO v_settings FROM public.school_settings WHERE id = 1;
  IF FOUND THEN
    IF NOT (v_dow = ANY(v_settings.active_days)) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'INACTIVE_DAY', 'message', 'Hari ini bukan hari aktif absensi.');
    END IF;
    IF v_local_time < v_settings.attendance_open_time OR v_local_time > v_settings.attendance_close_time THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'OUTSIDE_HOURS', 'message', 'Di luar jam buka/tutup absensi.');
    END IF;
  END IF;

  -- 3. Validasi format & waktu 5 detik (toleransi +-1 bucket)
  v_parts := string_to_array(trim(p_payload), '|');
  IF array_length(v_parts, 1) <> 4 OR v_parts[1] <> 'k1' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'FORMAT_INVALID', 'message', 'Format QR layar tidak dikenali.');
  END IF;

  v_kiosk_id := v_parts[2]::UUID;
  v_bucket := v_parts[3]::BIGINT;
  v_sig := v_parts[4];

  v_now_bucket := floor(extract(epoch FROM clock_timestamp()) * 1000 / 5000)::BIGINT;
  IF abs(v_now_bucket - v_bucket) > 1 THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'QR_EXPIRED', 'message', 'QR kedaluwarsa (>5 detik). Scan QR terbaru di layar.');
  END IF;

  SELECT qr_secret INTO v_secret FROM public.kiosk_screens WHERE id = v_kiosk_id AND is_active = true;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'KIOSK_NOT_FOUND', 'message', 'Layar QR tidak aktif.');
  END IF;

  v_expected_sig := encode(hmac(v_kiosk_id::TEXT || '|' || v_bucket::TEXT, v_secret, 'sha256'), 'hex');
  IF v_sig <> v_expected_sig THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'SIGNATURE_MISMATCH', 'message', 'Tanda tangan QR tidak valid.');
  END IF;

  -- 4. Catat absensi & cegah dobel di hari yang sama
  IF p_actor_type = 'student' THEN
    IF EXISTS (
      SELECT 1 FROM public.attendance_records
      WHERE student_id = p_actor_id
        AND (scanned_at AT TIME ZONE 'Asia/Jakarta')::DATE = v_local_date
    ) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_ATTENDED', 'message', 'Anda sudah absen hari ini.');
    END IF;

    INSERT INTO public.attendance_records (student_id, qr_bucket, qr_token, status)
    VALUES (p_actor_id, v_bucket, v_sig, 'hadir')
    RETURNING id INTO v_record_id;

    RETURN jsonb_build_object('ok', true, 'record_id', v_record_id, 'status', 'Hadir', 'message', 'Absensi berhasil: Hadir');
  ELSIF p_actor_type = 'teacher' THEN
    IF EXISTS (
      SELECT 1 FROM public.teacher_attendance_records
      WHERE teacher_id = p_actor_id
        AND (scanned_at AT TIME ZONE 'Asia/Jakarta')::DATE = v_local_date
    ) THEN
      RETURN jsonb_build_object('ok', false, 'reason', 'ALREADY_ATTENDED', 'message', 'Guru sudah absen hari ini.');
    END IF;

    INSERT INTO public.teacher_attendance_records (teacher_id, qr_bucket, qr_token, status)
    VALUES (p_actor_id, v_bucket, v_sig, 'masuk')
    RETURNING id INTO v_record_id;

    UPDATE public.teachers SET today_status = 'masuk' WHERE id = p_actor_id;
    RETURN jsonb_build_object('ok', true, 'record_id', v_record_id, 'status', 'Masuk', 'message', 'Absensi guru berhasil: Masuk');
  END IF;

  RETURN jsonb_build_object('ok', false, 'message', 'Peran tidak valid.');
END;
$$;

-- ============================================================================
-- RPC: STAFF UPSERT SISWA & GURU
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
      v_grade := split_part(v_clean_class, '-', 1);
      IF v_grade = '' THEN v_grade := '-'; END IF;
      INSERT INTO public.classes (name, grade_level) VALUES (v_clean_class, v_grade) RETURNING id INTO v_class_id;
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
    pin_hash = CASE WHEN nullif(trim(coalesce(p_pin, '')), '') IS NOT NULL THEN crypt(trim(p_pin), gen_salt('bf')) ELSE public.students.pin_hash END,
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
    pin_hash = CASE WHEN nullif(trim(coalesce(p_pin, '')), '') IS NOT NULL THEN crypt(trim(p_pin), gen_salt('bf')) ELSE public.teachers.pin_hash END
  RETURNING id INTO v_teacher_id;

  v_clean_class := trim(coalesce(p_homeroom_class_name, ''));
  IF v_clean_class <> '' THEN
    SELECT id INTO v_class_id FROM public.classes WHERE lower(name) = lower(v_clean_class) LIMIT 1;
    IF v_class_id IS NULL THEN
      v_grade := split_part(v_clean_class, '-', 1);
      IF v_grade = '' THEN v_grade := '-'; END IF;
      INSERT INTO public.classes (name, grade_level, homeroom_teacher_id) VALUES (v_clean_class, v_grade, v_teacher_id) RETURNING id INTO v_class_id;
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
GRANT SELECT, INSERT, UPDATE, DELETE ON public.school_settings, public.holidays,
  public.admins, public.kiosk_screens, public.subjects, public.teachers,
  public.classes, public.students, public.attendance_records,
  public.teacher_attendance_records, public.schedules, public.assignments,
  public.assignment_submissions, public.grades, public.announcements,
  public.teacher_notes TO anon, authenticated;

ALTER TABLE public.school_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.holidays ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admins ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.kiosk_screens ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subjects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teachers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.classes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.students ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendance_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teacher_attendance_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.schedules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.assignment_submissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.grades ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.announcements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.teacher_notes ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE
  t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'school_settings', 'holidays', 'admins', 'kiosk_screens', 'subjects',
    'teachers', 'classes', 'students', 'attendance_records',
    'teacher_attendance_records', 'schedules', 'assignments',
    'assignment_submissions', 'grades', 'announcements', 'teacher_notes'
  ] LOOP
    EXECUTE format('DROP POLICY IF EXISTS "Allow all %I" ON public.%I', t, t);
    EXECUTE format('CREATE POLICY "Allow all %I" ON public.%I FOR ALL USING (true) WITH CHECK (true)', t, t);
  END LOOP;
END;
$$;
