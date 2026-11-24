const SUPABASE_URL = 'https://rmdgqiyysumitteomhye.supabase.co';
const SUPABASE_KEY = 'sb_publishable_w-sAMjuvE5-LjqsPTQ8bZw_PhBbLLux';

const sb = window.supabase.createClient(SUPABASE_URL, SUPABASE_KEY);

let state = {
  classes: [],
  students: [],
  teachers: [],
  announcements: [],
  parsedRows: [],
};

const TAB_TITLES = {
  excel: 'Upload Data Excel',
  siswa: 'Kelola Data Siswa',
  guru: 'Kelola Data Guru',
  kelas: 'Kelola Kelas & Jadwal',
  pengumuman: 'Pengumuman Sekolah',
};

function showToast(msg, isError = false) {
  const el = document.getElementById('toast');
  el.textContent = msg;
  el.className = isError ? 'toast error' : 'toast';
  setTimeout(() => el.classList.add('hidden'), 5000);
}

// Navigasi Tab
document.querySelectorAll('.nav-btn').forEach((btn) => {
  btn.addEventListener('click', () => {
    document.querySelectorAll('.nav-btn').forEach((b) => b.classList.remove('active'));
    document.querySelectorAll('.tab-panel').forEach((p) => p.classList.remove('active'));
    btn.classList.add('active');
    const tab = btn.dataset.tab;
    document.getElementById(`tab-${tab}`).classList.add('active');
    document.getElementById('pageTitle').textContent = TAB_TITLES[tab] || 'Dashboard';
  });
});

async function loadAllData() {
  try {
    const [clsRes, stRes, tcRes, anRes] = await Promise.all([
      sb.from('classes').select('id, name, grade_level, homeroom_teacher_id, teachers(full_name)').order('name'),
      sb.from('students').select('id, nisn, full_name, is_active, classes(name)').order('full_name'),
      sb.from('teachers').select('id, nip, full_name, subject, today_status').order('full_name'),
      sb.from('announcements').select('id, title, body, published_at, classes(name)').order('published_at', { ascending: false }).limit(20),
    ]);

    if (clsRes.error) throw clsRes.error;
    if (stRes.error) throw stRes.error;
    if (tcRes.error) throw tcRes.error;

    state.classes = clsRes.data || [];
    state.students = stRes.data || [];
    state.teachers = tcRes.data || [];
    state.announcements = anRes.data || [];

    renderDropdowns();
    renderStudents();
    renderTeachers();
    renderClasses();
    renderAnnouncements();
  } catch (err) {
    showToast(`Gagal memuat data Supabase: ${err.message}`, true);
  }
}

function renderDropdowns() {
  const classDatalist = document.getElementById('classListOptions');
  classDatalist.innerHTML = state.classes
    .map((c) => `<option value="${escapeHtml(c.name)}"></option>`)
    .join('');

  const teacherOptions = `<option value="">-- Tanpa Wali Kelas --</option>` +
    state.teachers.map((t) => `<option value="${t.id}">${escapeHtml(t.full_name)} (${escapeHtml(t.subject)})</option>`).join('');
  document.getElementById('clTeacher').innerHTML = teacherOptions;

  const scTeacher = state.teachers.map((t) => `<option value="${t.id}">${escapeHtml(t.full_name)}</option>`).join('');
  document.getElementById('scTeacher').innerHTML = scTeacher;

  const classSelectOpts = state.classes.map((c) => `<option value="${c.id}">${escapeHtml(c.name)}</option>`).join('');
  document.getElementById('scClass').innerHTML = classSelectOpts;
  document.getElementById('anClass').innerHTML = `<option value="">Semua Kelas</option>${classSelectOpts}`;
}

function renderStudents() {
  const q = (document.getElementById('studentSearch').value || '').toLowerCase();
  const filtered = state.students.filter((s) =>
    s.nisn.toLowerCase().includes(q) ||
    s.full_name.toLowerCase().includes(q) ||
    (s.classes?.name || '').toLowerCase().includes(q)
  );
  document.getElementById('studentCount').textContent = state.students.length;
  document.getElementById('studentTableBody').innerHTML = filtered.map((s) => `
    <tr>
      <td><code>${escapeHtml(s.nisn)}</code></td>
      <td>${escapeHtml(s.full_name)}</td>
      <td>${escapeHtml(s.classes?.name || '-')}</td>
      <td><span class="badge">${s.is_active ? 'Aktif' : 'Nonaktif'}</span></td>
      <td><button class="btn btn-danger" onclick="deleteStudent('${s.id}')">Hapus</button></td>
    </tr>
  `).join('');
}

function renderTeachers() {
  document.getElementById('teacherCount').textContent = state.teachers.length;
  document.getElementById('teacherTableBody').innerHTML = state.teachers.map((t) => `
    <tr>
      <td><code>${escapeHtml(t.nip)}</code></td>
      <td>${escapeHtml(t.full_name)}</td>
      <td>${escapeHtml(t.subject)}</td>
      <td><span class="badge">${escapeHtml((t.today_status || 'belum_absen').toUpperCase())}</span></td>
      <td><button class="btn btn-danger" onclick="deleteTeacher('${t.id}')">Hapus</button></td>
    </tr>
  `).join('');
}

function renderClasses() {
  document.getElementById('classTableBody').innerHTML = state.classes.map((c) => `
    <tr>
      <td><strong>${escapeHtml(c.name)}</strong></td>
      <td>${escapeHtml(c.grade_level)}</td>
      <td>${escapeHtml(c.teachers?.full_name || '-')}</td>
      <td><button class="btn btn-danger" onclick="deleteClass('${c.id}')">Hapus</button></td>
    </tr>
  `).join('');
}

function renderAnnouncements() {
  const list = document.getElementById('announcementList');
  if (!state.announcements.length) {
    list.innerHTML = '<p class="subtitle">Belum ada pengumuman.</p>';
    return;
  }
  list.innerHTML = state.announcements.map((a) => `
    <div class="announcement-item">
      <h4>${escapeHtml(a.title)} (${escapeHtml(a.classes?.name || 'Semua Kelas')})</h4>
      <p>${escapeHtml(a.body)}</p>
    </div>
  `).join('');
}

// =========================================================================
// EXCEL PARSER & IMPORT
// =========================================================================
document.getElementById('excelFile').addEventListener('change', async (e) => {
  const file = e.target.files[0];
  if (!file) return;
  try {
    const buffer = await file.arrayBuffer();
    const wb = XLSX.read(buffer, { type: 'array' });
    const firstSheet = wb.Sheets[wb.SheetNames[0]];
    const rows = XLSX.utils.sheet_to_json(firstSheet, { defval: '' });
    state.parsedRows = rows;
    renderExcelPreview(rows);
  } catch (err) {
    showToast(`Gagal membaca file Excel: ${err.message}`, true);
  }
});

function renderExcelPreview(rows) {
  const wrap = document.getElementById('excelPreviewWrap');
  const table = document.getElementById('excelPreviewTable');
  if (!rows.length) {
    wrap.classList.add('hidden');
    showToast('File Excel kosong.', true);
    return;
  }
  wrap.classList.remove('hidden');
  document.getElementById('excelCountText').textContent = `${rows.length} baris siap diimport`;

  const cols = Object.keys(rows[0]);
  const thead = `<thead><tr>${cols.map((c) => `<th>${escapeHtml(c)}</th>`).join('')}</tr></thead>`;
  const tbody = `<tbody>${rows.slice(0, 50).map((r) => `<tr>${cols.map((c) => `<td>${escapeHtml(String(r[c] ?? ''))}</td>`).join('')}</tr>`).join('')}</tbody>`;
  table.innerHTML = thead + tbody;
}

document.getElementById('importExcelBtn').addEventListener('click', async () => {
  if (!state.parsedRows.length) return;
  const target = document.getElementById('excelTarget').value;
  let success = 0;
  let failed = 0;

  for (const row of state.parsedRows) {
    try {
      if (target === 'students') {
        const nisn = String(row.nisn || row.NISN || '').trim();
        const fullName = String(row.full_name || row.nama || row.Nama || '').trim();
        const className = String(row.class_name || row.kelas || row.Kelas || '').trim();
        const pin = String(row.pin || row.PIN || '123456').trim();
        const photoUrl = String(row.photo_url || row.foto || '').trim();
        if (!nisn || !fullName) { failed++; continue; }

        const { error } = await sb.rpc('staff_upsert_student', {
          p_nisn: nisn,
          p_full_name: fullName,
          p_class_name: className,
          p_pin: pin,
          p_photo_url: photoUrl || null,
        });
        if (error) throw error;
        success++;
      } else {
        const nip = String(row.nip || row.NIP || row.niy || '').trim();
        const fullName = String(row.full_name || row.nama || row.Nama || '').trim();
        const subject = String(row.subject || row.mapel || row.Mapel || 'Umum').trim();
        const phone = String(row.phone || row.hp || '').trim();
        const pin = String(row.pin || row.PIN || '123456').trim();
        const homeroom = String(row.homeroom_class_name || row.wali_kelas || '').trim();
        if (!nip || !fullName) { failed++; continue; }

        const { error } = await sb.rpc('staff_upsert_teacher', {
          p_nip: nip,
          p_full_name: fullName,
          p_subject: subject,
          p_phone: phone || null,
          p_pin: pin,
          p_photo_url: null,
          p_homeroom_class_name: homeroom || null,
        });
        if (error) throw error;
        success++;
      }
    } catch (_) {
      failed++;
    }
  }

  showToast(`Import selesai: ${success} berhasil, ${failed} gagal.`, failed > 0 && success === 0);
  await loadAllData();
});

// Download Template Excel
document.getElementById('dlStudentTplBtn').addEventListener('click', () => {
  const ws = XLSX.utils.json_to_sheet([
    { nisn: '0081112223', full_name: 'Nama Siswa', class_name: 'XI IPA 1', pin: '123456', photo_url: '' },
  ]);
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, 'Siswa');
  XLSX.writeFile(wb, 'template_siswa.xlsx');
});

document.getElementById('dlTeacherTplBtn').addEventListener('click', () => {
  const ws = XLSX.utils.json_to_sheet([
    { nip: '198501012010011001', full_name: 'Nama Guru, S.Pd.', subject: 'Matematika', phone: '08123456789', pin: '123456', homeroom_class_name: 'XI IPA 1' },
  ]);
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, 'Guru');
  XLSX.writeFile(wb, 'template_guru.xlsx');
});

// =========================================================================
// FORM TAMBAH LANGSUNG DARI WEB
// =========================================================================
document.getElementById('studentForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const { error } = await sb.rpc('staff_upsert_student', {
    p_nisn: document.getElementById('stNisn').value.trim(),
    p_full_name: document.getElementById('stName').value.trim(),
    p_class_name: document.getElementById('stClass').value.trim(),
    p_pin: document.getElementById('stPin').value.trim(),
    p_photo_url: document.getElementById('stPhoto').value.trim() || null,
  });
  if (error) return showToast(error.message, true);
  e.target.reset();
  document.getElementById('stPin').value = '123456';
  showToast('Data siswa berhasil disimpan.');
  await loadAllData();
});

document.getElementById('teacherForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const { error } = await sb.rpc('staff_upsert_teacher', {
    p_nip: document.getElementById('tcNip').value.trim(),
    p_full_name: document.getElementById('tcName').value.trim(),
    p_subject: document.getElementById('tcSubject').value.trim(),
    p_phone: document.getElementById('tcPhone').value.trim() || null,
    p_pin: document.getElementById('tcPin').value.trim(),
    p_photo_url: document.getElementById('tcPhoto').value.trim() || null,
    p_homeroom_class_name: document.getElementById('tcHomeroom').value.trim() || null,
  });
  if (error) return showToast(error.message, true);
  e.target.reset();
  document.getElementById('tcPin').value = '123456';
  showToast('Data guru berhasil disimpan.');
  await loadAllData();
});

document.getElementById('classForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const teacherId = document.getElementById('clTeacher').value || null;
  const { error } = await sb.from('classes').upsert({
    name: document.getElementById('clName').value.trim(),
    grade_level: document.getElementById('clGrade').value.trim(),
    homeroom_teacher_id: teacherId,
  }, { onConflict: 'name' });
  if (error) return showToast(error.message, true);
  e.target.reset();
  showToast('Kelas berhasil disimpan.');
  await loadAllData();
});

document.getElementById('scheduleForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const { error } = await sb.from('schedules').insert({
    class_id: document.getElementById('scClass').value,
    teacher_id: document.getElementById('scTeacher').value,
    subject: document.getElementById('scSubject').value.trim(),
    day_of_week: Number(document.getElementById('scDay').value),
    start_time: document.getElementById('scStart').value,
    end_time: document.getElementById('scEnd').value,
    room: document.getElementById('scRoom').value.trim() || '-',
  });
  if (error) return showToast(error.message, true);
  e.target.reset();
  showToast('Jadwal berhasil ditambahkan.');
});

document.getElementById('announcementForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const { error } = await sb.from('announcements').insert({
    title: document.getElementById('anTitle').value.trim(),
    body: document.getElementById('anBody').value.trim(),
    target_class_id: document.getElementById('anClass').value || null,
  });
  if (error) return showToast(error.message, true);
  e.target.reset();
  showToast('Pengumuman berhasil dikirim.');
  await loadAllData();
});

window.deleteStudent = async (id) => {
  const { error } = await sb.from('students').delete().eq('id', id);
  if (error) return showToast(error.message, true);
  showToast('Siswa dihapus.');
  await loadAllData();
};

window.deleteTeacher = async (id) => {
  const { error } = await sb.from('teachers').delete().eq('id', id);
  if (error) return showToast(error.message, true);
  showToast('Guru dihapus.');
  await loadAllData();
};

window.deleteClass = async (id) => {
  const { error } = await sb.from('classes').delete().eq('id', id);
  if (error) return showToast(error.message, true);
  showToast('Kelas dihapus.');
  await loadAllData();
};

document.getElementById('studentSearch').addEventListener('input', renderStudents);
document.getElementById('refreshBtn').addEventListener('click', loadAllData);

function escapeHtml(str) {
  return String(str)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

loadAllData();
