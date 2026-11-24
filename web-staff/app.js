const SUPABASE_URL = 'https://rmdgqiyysumitteomhye.supabase.co';
const SUPABASE_KEY = 'sb_publishable_w-sAMjuvE5-LjqsPTQ8bZw_PhBbLLux';
const sb = window.supabase.createClient(SUPABASE_URL, SUPABASE_KEY);

let state = {
  role: null, // 'admin' | 'kiosk'
  user: null,
  needsFirstAdmin: false,
  classes: [],
  subjects: [],
  students: [],
  teachers: [],
  holidays: [],
  kiosks: [],
  announcements: [],
  parsedRows: [],
};

let kioskTimer = null;
let lastKioskBucket = 0;

function showToast(msg, isError = false) {
  const el = document.getElementById('toast');
  if (!el) return;
  el.textContent = msg;
  el.className = isError ? 'toast error' : 'toast';
  setTimeout(() => el.classList.add('hidden'), 4500);
}

function validateAndLockForm(form) {
  const requiredFields = form.querySelectorAll('[required]');
  let valid = true;
  requiredFields.forEach((f) => {
    f.classList.remove('invalid');
    if (!String(f.value || '').trim()) {
      f.classList.add('invalid');
      valid = false;
    }
  });
  if (!valid) {
    form.classList.remove('shake');
    void form.offsetWidth;
    form.classList.add('shake');
    showToast('Mohon lengkapi semua field yang wajib diisi.', true);
    return null;
  }
  const btn = form.querySelector('button[type="submit"]');
  if (btn) {
    if (btn.disabled) return null;
    btn.disabled = true;
  }
  return () => {
    if (btn) btn.disabled = false;
  };
}

// =========================================================================
// AUTH & KIOSK QR
// =========================================================================
async function initAuth() {
  const saved = localStorage.getItem('portal_web_session');
  if (saved) {
    try {
      const parsed = JSON.parse(saved);
      state.role = parsed.role;
      state.user = parsed.user;
      return enterRoleView();
    } catch (_) {}
  }

  try {
    const { data } = await sb.rpc('needs_first_admin');
    state.needsFirstAdmin = Boolean(data);
    if (state.needsFirstAdmin) {
      document.getElementById('authSubtitle').textContent = 'Buat akun Admin pertama';
      document.getElementById('firstAdminNameWrap').classList.remove('hidden');
      document.getElementById('authFullName').required = true;
      document.getElementById('authSubmitBtn').textContent = 'Buat Admin Pertama';
    }
  } catch (_) {}
}

document.getElementById('authForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;

  const alertBox = document.getElementById('authAlert');
  alertBox.classList.add('hidden');

  try {
    const username = document.getElementById('authUsername').value.trim();
    const pin = document.getElementById('authPin').value.trim();

    if (state.needsFirstAdmin) {
      const fullName = document.getElementById('authFullName').value.trim();
      const { data, error } = await sb.rpc('create_first_admin', {
        p_username: username,
        p_full_name: fullName,
        p_pin: pin,
      });
      if (error) throw error;
      if (!data.ok) throw new Error(data.message);
      state.role = 'admin';
      state.user = data.admin;
    } else {
      const { data, error } = await sb.rpc('verify_admin_or_kiosk_login', {
        p_username: username,
        p_pin: pin,
      });
      if (error) throw error;
      if (!data.ok) throw new Error(data.message);
      state.role = data.role;
      state.user = data.user;
    }

    localStorage.setItem('portal_web_session', JSON.stringify({
      role: state.role,
      user: state.user,
    }));
    await enterRoleView();
  } catch (err) {
    alertBox.textContent = err.message;
    alertBox.classList.remove('hidden');
  } finally {
    unlock();
  }
});

async function enterRoleView() {
  document.getElementById('authView').classList.add('hidden');
  if (state.role === 'kiosk') {
    document.getElementById('adminView').classList.add('hidden');
    document.getElementById('kioskView').classList.remove('hidden');
    document.getElementById('kioskLabel').textContent = state.user.label || 'Layar QR';
    startKioskQrLoop();
  } else {
    document.getElementById('kioskView').classList.add('hidden');
    document.getElementById('adminView').classList.remove('hidden');
    document.getElementById('adminNameDisplay').textContent = state.user.full_name || state.user.username;
    await loadAllData();
  }
}

function logoutWeb() {
  if (kioskTimer) clearInterval(kioskTimer);
  localStorage.removeItem('portal_web_session');
  location.reload();
}

document.getElementById('adminLogoutBtn').addEventListener('click', logoutWeb);
document.getElementById('kioskLogoutBtn').addEventListener('click', logoutWeb);

async function hmacSha256Hex(secret, message) {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey(
    'raw',
    enc.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign']
  );
  const sig = await crypto.subtle.sign('HMAC', key, enc.encode(message));
  return Array.from(new Uint8Array(sig))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

async function renderKioskQr(bucket) {
  const kioskId = state.user.id;
  const secret = state.user.qr_secret;
  const sig = await hmacSha256Hex(secret, `${kioskId}|${bucket}`);
  const payload = `k1|${kioskId}|${bucket}|${sig}`;

  const box = document.getElementById('kioskQrBox');
  box.innerHTML = '';
  new QRCode(box, {
    text: payload,
    width: 280,
    height: 280,
    colorDark: '#111827',
    colorLight: '#ffffff',
  });
}

function startKioskQrLoop() {
  if (kioskTimer) clearInterval(kioskTimer);
  const tick = () => {
    const b = Math.floor(Date.now() / 5000);
    if (b !== lastKioskBucket) {
      lastKioskBucket = b;
      renderKioskQr(b);
    }
  };
  tick();
  kioskTimer = setInterval(tick, 500);
}

// =========================================================================
// ADMIN TABS & DATA LOADING
// =========================================================================
const TAB_TITLES = {
  pengaturan: 'Pengaturan Sekolah & Hari Libur',
  mapel: 'Kelola Mata Pelajaran',
  guru: 'Kelola Akun Guru',
  kelas: 'Kelola Kelas & Jadwal',
  siswa: 'Kelola Akun Murid',
  layar: 'Kelola Akun Layar QR',
  excel: 'Upload Data Excel',
  pengumuman: 'Pengumuman Sekolah',
};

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
    const [setRes, holRes, subRes, clsRes, stRes, tcRes, ksRes, anRes] = await Promise.all([
      sb.from('school_settings').select('*').eq('id', 1).maybeSingle(),
      sb.from('holidays').select('*').order('holiday_date', { ascending: false }),
      sb.from('subjects').select('*').order('name'),
      sb.from('classes').select('id, name, grade_level, homeroom_teacher_id, teachers(full_name)').order('name'),
      sb.from('students').select('id, nisn, full_name, is_active, classes(name)').order('full_name'),
      sb.from('teachers').select('id, nip, full_name, subject, today_status, is_active').order('full_name'),
      sb.from('kiosk_screens').select('id, username, label, is_active').order('username'),
      sb.from('announcements').select('id, title, body, published_at, classes(name)').order('published_at', { ascending: false }).limit(20),
    ]);

    if (setRes.data) {
      document.getElementById('setOpen').value = String(setRes.data.attendance_open_time || '00:00').slice(0, 5);
      document.getElementById('setClose').value = String(setRes.data.attendance_close_time || '23:59').slice(0, 5);
      document.getElementById('setYellow').value = setRes.data.yellow_threshold ?? 3;
      document.getElementById('setRed').value = setRes.data.red_threshold ?? 6;
      const days = setRes.data.active_days || [];
      document.querySelectorAll('input[name="activeDay"]').forEach((c) => {
        c.checked = days.includes(Number(c.value));
      });
    }

    state.holidays = holRes.data || [];
    state.subjects = subRes.data || [];
    state.classes = clsRes.data || [];
    state.students = stRes.data || [];
    state.teachers = tcRes.data || [];
    state.kiosks = ksRes.data || [];
    state.announcements = anRes.data || [];

    renderDropdowns();
    renderHolidays();
    renderSubjects();
    renderStudents();
    renderTeachers();
    renderClasses();
    renderKiosks();
    renderAnnouncements();
  } catch (err) {
    showToast(`Gagal memuat data: ${err.message}`, true);
  }
}

function renderDropdowns() {
  document.getElementById('classListOptions').innerHTML = state.classes
    .map((c) => `<option value="${esc(c.name)}"></option>`).join('');
  document.getElementById('subjectListOptions').innerHTML = state.subjects
    .map((s) => `<option value="${esc(s.name)}"></option>`).join('');

  const teacherOpts = `<option value="">-- Tanpa Wali --</option>` +
    state.teachers.map((t) => `<option value="${t.id}">${esc(t.full_name)}</option>`).join('');
  document.getElementById('clTeacher').innerHTML = teacherOpts;
  document.getElementById('scTeacher').innerHTML = state.teachers
    .map((t) => `<option value="${t.id}">${esc(t.full_name)}</option>`).join('');

  const classOpts = state.classes.map((c) => `<option value="${c.id}">${esc(c.name)}</option>`).join('');
  document.getElementById('scClass').innerHTML = classOpts;
  document.getElementById('anClass').innerHTML = `<option value="">Semua Kelas</option>${classOpts}`;
}

function renderHolidays() {
  document.getElementById('holidayTableBody').innerHTML = state.holidays.map((h) => `
    <tr>
      <td><code>${esc(h.holiday_date)}</code></td>
      <td>${esc(h.description)}</td>
      <td><button class="btn btn-danger" onclick="delRow('holidays','${h.id}')">Hapus</button></td>
    </tr>
  `).join('');
}

function renderSubjects() {
  document.getElementById('subjectTableBody').innerHTML = state.subjects.map((s) => `
    <tr>
      <td><strong>${esc(s.name)}</strong></td>
      <td><button class="btn btn-danger" onclick="delRow('subjects','${s.id}')">Hapus</button></td>
    </tr>
  `).join('');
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
      <td><code>${esc(s.nisn)}</code></td>
      <td>${esc(s.full_name)}</td>
      <td>${esc(s.classes?.name || '-')}</td>
      <td><span class="badge">${s.is_active ? 'Aktif' : 'Nonaktif'}</span></td>
      <td class="btn-group">
        <button class="btn btn-outline btn-sm" onclick="toggleStudentActive('${s.id}', ${!s.is_active})">${s.is_active ? 'Nonaktifkan' : 'Aktifkan'}</button>
        <button class="btn btn-outline btn-sm" onclick="resetPin('student','${s.id}')">Reset PIN</button>
        <button class="btn btn-danger" onclick="delRow('students','${s.id}')">Hapus</button>
      </td>
    </tr>
  `).join('');
}

function renderTeachers() {
  document.getElementById('teacherCount').textContent = state.teachers.length;
  document.getElementById('teacherTableBody').innerHTML = state.teachers.map((t) => `
    <tr>
      <td><code>${esc(t.nip)}</code></td>
      <td>${esc(t.full_name)}</td>
      <td>${esc(t.subject)}</td>
      <td><span class="badge">${esc((t.today_status || 'belum_absen').toUpperCase())}</span></td>
      <td class="btn-group">
        <button class="btn btn-outline btn-sm" onclick="resetPin('teacher','${t.id}')">Reset PIN</button>
        <button class="btn btn-danger" onclick="delRow('teachers','${t.id}')">Hapus</button>
      </td>
    </tr>
  `).join('');
}

function renderClasses() {
  document.getElementById('classTableBody').innerHTML = state.classes.map((c) => `
    <tr>
      <td><strong>${esc(c.name)}</strong></td>
      <td>${esc(c.grade_level)}</td>
      <td>${esc(c.teachers?.full_name || '-')}</td>
      <td><button class="btn btn-danger" onclick="delRow('classes','${c.id}')">Hapus</button></td>
    </tr>
  `).join('');
}

function renderKiosks() {
  document.getElementById('kioskTableBody').innerHTML = state.kiosks.map((k) => `
    <tr>
      <td><code>${esc(k.username)}</code></td>
      <td>${esc(k.label)}</td>
      <td><span class="badge">${k.is_active ? 'Aktif' : 'Nonaktif'}</span></td>
      <td><button class="btn btn-danger" onclick="delRow('kiosk_screens','${k.id}')">Hapus</button></td>
    </tr>
  `).join('');
}

function renderAnnouncements() {
  const list = document.getElementById('announcementList');
  list.innerHTML = state.announcements.map((a) => `
    <div class="announcement-item">
      <h4>${esc(a.title)} (${esc(a.classes?.name || 'Semua Kelas')})</h4>
      <p>${esc(a.body)}</p>
    </div>
  `).join('') || '<p class="subtitle">Belum ada pengumuman.</p>';
}

// =========================================================================
// FORM SUBMISSIONS
// =========================================================================
document.getElementById('settingsForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const days = Array.from(document.querySelectorAll('input[name="activeDay"]:checked')).map((c) => Number(c.value));
    const { error } = await sb.from('school_settings').upsert({
      id: 1,
      attendance_open_time: document.getElementById('setOpen').value,
      attendance_close_time: document.getElementById('setClose').value,
      yellow_threshold: Number(document.getElementById('setYellow').value),
      red_threshold: Number(document.getElementById('setRed').value),
      active_days: days,
    });
    if (error) throw error;
    showToast('Pengaturan absensi disimpan.');
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('holidayForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const { error } = await sb.from('holidays').upsert({
      holiday_date: document.getElementById('holDate').value,
      description: document.getElementById('holDesc').value.trim(),
    }, { onConflict: 'holiday_date' });
    if (error) throw error;
    e.target.reset();
    showToast('Hari libur ditambahkan.');
    await loadAllData();
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('subjectForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const { error } = await sb.from('subjects').upsert({
      name: document.getElementById('subName').value.trim(),
    }, { onConflict: 'name' });
    if (error) throw error;
    e.target.reset();
    showToast('Mata pelajaran disimpan.');
    await loadAllData();
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('teacherForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    let photoUrl = document.getElementById('tcPhoto').value.trim() || null;
    const file = document.getElementById('tcPhotoFile').files[0];
    if (file) {
      const ext = file.name.split('.').pop();
      const path = `teachers/${Date.now()}.${ext}`;
      const { error: upErr } = await sb.storage.from('foto').upload(path, file, { upsert: true });
      if (!upErr) {
        photoUrl = sb.storage.from('foto').getPublicUrl(path).data.publicUrl;
      }
    }
    const { error } = await sb.rpc('staff_upsert_teacher', {
      p_nip: document.getElementById('tcNip').value.trim(),
      p_full_name: document.getElementById('tcName').value.trim(),
      p_subject: document.getElementById('tcSubject').value.trim(),
      p_phone: null,
      p_pin: document.getElementById('tcPin').value.trim(),
      p_photo_url: photoUrl,
      p_homeroom_class_name: document.getElementById('tcHomeroom').value.trim() || null,
    });
    if (error) throw error;
    e.target.reset();
    document.getElementById('tcPin').value = '123456';
    showToast('Guru berhasil disimpan.');
    await loadAllData();
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('classForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const { error } = await sb.from('classes').upsert({
      name: document.getElementById('clName').value.trim(),
      grade_level: document.getElementById('clGrade').value.trim(),
      homeroom_teacher_id: document.getElementById('clTeacher').value || null,
    }, { onConflict: 'name' });
    if (error) throw error;
    e.target.reset();
    showToast('Kelas berhasil disimpan.');
    await loadAllData();
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('scheduleForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const { error } = await sb.from('schedules').insert({
      class_id: document.getElementById('scClass').value,
      teacher_id: document.getElementById('scTeacher').value,
      subject: document.getElementById('scSubject').value.trim(),
      day_of_week: Number(document.getElementById('scDay').value),
      start_time: document.getElementById('scStart').value,
      end_time: document.getElementById('scEnd').value,
      room: document.getElementById('scRoom').value.trim() || '-',
    });
    if (error) throw error;
    e.target.reset();
    showToast('Jadwal berhasil ditambahkan.');
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('studentForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const { error } = await sb.rpc('staff_upsert_student', {
      p_nisn: document.getElementById('stNisn').value.trim(),
      p_full_name: document.getElementById('stName').value.trim(),
      p_class_name: document.getElementById('stClass').value.trim(),
      p_pin: document.getElementById('stPin').value.trim(),
      p_photo_url: null,
    });
    if (error) throw error;
    e.target.reset();
    document.getElementById('stPin').value = '123456';
    showToast('Murid berhasil disimpan.');
    await loadAllData();
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('kioskForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const { error } = await sb.rpc('admin_create_kiosk', {
      p_username: document.getElementById('ksUser').value.trim(),
      p_label: document.getElementById('ksLabel').value.trim(),
      p_pin: document.getElementById('ksPin').value.trim(),
    });
    if (error) throw error;
    e.target.reset();
    document.getElementById('ksPin').value = '123456';
    showToast('Akun Layar QR disimpan.');
    await loadAllData();
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

document.getElementById('announcementForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const unlock = validateAndLockForm(e.target);
  if (!unlock) return;
  try {
    const { error } = await sb.from('announcements').insert({
      title: document.getElementById('anTitle').value.trim(),
      body: document.getElementById('anBody').value.trim(),
      target_class_id: document.getElementById('anClass').value || null,
    });
    if (error) throw error;
    e.target.reset();
    showToast('Pengumuman berhasil dikirim.');
    await loadAllData();
  } catch (err) {
    showToast(err.message, true);
  } finally {
    unlock();
  }
});

// Excel Handlers
document.getElementById('excelFile').addEventListener('change', async (e) => {
  const file = e.target.files[0];
  if (!file) return;
  const buffer = await file.arrayBuffer();
  const wb = XLSX.read(buffer, { type: 'array' });
  const rows = XLSX.utils.sheet_to_json(wb.Sheets[wb.SheetNames[0]], { defval: '' });
  state.parsedRows = rows;
  const wrap = document.getElementById('excelPreviewWrap');
  if (!rows.length) { wrap.classList.add('hidden'); return; }
  wrap.classList.remove('hidden');
  document.getElementById('excelCountText').textContent = `${rows.length} baris siap diimport`;
  const cols = Object.keys(rows[0]);
  document.getElementById('excelPreviewTable').innerHTML =
    `<thead><tr>${cols.map((c) => `<th>${esc(c)}</th>`).join('')}</tr></thead>` +
    `<tbody>${rows.slice(0, 50).map((r) => `<tr>${cols.map((c) => `<td>${esc(r[c])}</td>`).join('')}</tr>`).join('')}</tbody>`;
});

document.getElementById('importExcelBtn').addEventListener('click', async () => {
  const target = document.getElementById('excelTarget').value;
  let ok = 0;
  for (const r of state.parsedRows) {
    if (target === 'students') {
      const nisn = String(r.nisn || r.NISN || '').trim();
      const name = String(r.full_name || r.nama || '').trim();
      const cls = String(r.class_name || r.kelas || '').trim();
      const pin = String(r.pin || r.PIN || '123456').trim();
      if (!nisn || !name) continue;
      const { error } = await sb.rpc('staff_upsert_student', { p_nisn: nisn, p_full_name: name, p_class_name: cls, p_pin: pin });
      if (!error) ok++;
    } else {
      const nip = String(r.nip || r.NIP || '').trim();
      const name = String(r.full_name || r.nama || '').trim();
      const sub = String(r.subject || r.mapel || 'Umum').trim();
      const pin = String(r.pin || r.PIN || '123456').trim();
      const homeroom = String(r.homeroom_class_name || r.wali_kelas || '').trim();
      if (!nip || !name) continue;
      const { error } = await sb.rpc('staff_upsert_teacher', { p_nip: nip, p_full_name: name, p_subject: sub, p_pin: pin, p_homeroom_class_name: homeroom || null });
      if (!error) ok++;
    }
  }
  showToast(`Import selesai: ${ok} data tersimpan.`);
  await loadAllData();
});

document.getElementById('dlStudentTplBtn').addEventListener('click', () => {
  const ws = XLSX.utils.json_to_sheet([{ nisn: '0081112223', full_name: 'Nama Murid', class_name: 'X-A', pin: '123456' }]);
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, 'Siswa');
  XLSX.writeFile(wb, 'template_siswa.xlsx');
});

document.getElementById('dlTeacherTplBtn').addEventListener('click', () => {
  const ws = XLSX.utils.json_to_sheet([{ nip: '198501012010011001', full_name: 'Nama Guru', subject: 'Matematika', pin: '123456', homeroom_class_name: 'X-A' }]);
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, 'Guru');
  XLSX.writeFile(wb, 'template_guru.xlsx');
});

window.toggleStudentActive = async (id, nextActive) => {
  const { error } = await sb.from('students').update({ is_active: nextActive }).eq('id', id);
  if (error) return showToast(error.message, true);
  showToast(nextActive ? 'Murid diaktifkan.' : 'Murid dinonaktifkan.');
  await loadAllData();
};

window.resetPin = async (role, id) => {
  const newPin = prompt('Masukkan PIN/Password baru:');
  if (!newPin || !newPin.trim()) return;
  const { error } = await sb.rpc('staff_reset_pin', { p_role: role, p_id: id, p_new_pin: newPin.trim() });
  if (error) return showToast(error.message, true);
  showToast('PIN/Password berhasil direset.');
};

window.delRow = async (table, id) => {
  const { error } = await sb.from(table).delete().eq('id', id);
  if (error) return showToast(error.message, true);
  showToast('Data dihapus.');
  await loadAllData();
};

document.getElementById('studentSearch').addEventListener('input', renderStudents);
document.getElementById('refreshBtn').addEventListener('click', loadAllData);

function esc(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

initAuth();
