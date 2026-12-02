import { createRouter, createWebHistory } from 'vue-router'
import { supabase } from '@/lib/supabase'
import { useAuthStore } from '@/stores/authStore'

const routes = [
  {
    path: '/',
    redirect: '/login'
  },
  {
    path: '/login',
    name: 'Login',
    component: () => import('@/views/auth/LoginView.vue'),
    meta: { layout: 'auth' }
  },
  {
    path: '/register',
    name: 'Register',
    component: () => import('@/views/auth/RegisterView.vue'),
    meta: { layout: 'auth' }
  },
  {
    path: '/pending',
    name: 'Pending',
    component: () => import('@/views/auth/PendingView.vue'),
    meta: { layout: 'auth' }
  },
  {
    path: '/qr-saya',
    name: 'QrSaya',
    component: () => import('@/views/user/QrSayaView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/riwayat',
    name: 'RiwayatUser',
    component: () => import('@/views/user/RiwayatView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/profil',
    name: 'ProfilUser',
    component: () => import('@/views/user/ProfilView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/quran',
    name: 'DaftarSurat',
    component: () => import('@/views/user/quran/DaftarSuratView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/quran/:nomor',
    name: 'BacaSurat',
    component: () => import('@/views/user/quran/BacaSuratView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/quran/:nomor/tafsir',
    name: 'TafsirSurat',
    component: () => import('@/views/user/quran/TafsirSuratView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/amalan',
    name: 'AmalanHarian',
    component: () => import('@/views/user/amalan/AmalanHarianView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/amalan/kalender',
    name: 'KalenderAmalan',
    component: () => import('@/views/user/amalan/KalenderAmalanView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/amalan/progress',
    name: 'ProgressAmalan',
    component: () => import('@/views/user/amalan/ProgressAmalanView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/catatan',
    name: 'DaftarCatatan',
    component: () => import('@/views/user/catatan/DaftarCatatanView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/catatan/tambah',
    name: 'TambahCatatan',
    component: () => import('@/views/user/catatan/FormCatatanView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/catatan/:id/edit',
    name: 'EditCatatan',
    component: () => import('@/views/user/catatan/FormCatatanView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/catatan/:id',
    name: 'DetailCatatan',
    component: () => import('@/views/user/catatan/DetailCatatanView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/tahfidz',
    name: 'TahfidzDashboard',
    component: () => import('@/views/user/tahfidz/TahfidzDashboardView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/tahfidz/target',
    name: 'TahfidzTarget',
    component: () => import('@/views/user/tahfidz/TahfidzTargetView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/tahfidz/target/:id',
    name: 'TahfidzTargetDetail',
    component: () => import('@/views/user/tahfidz/TahfidzTargetDetailView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/tahfidz/menghafal/:id',
    name: 'TahfidzMemorization',
    component: () => import('@/views/user/tahfidz/TahfidzMemorizationView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/tahfidz/setor',
    name: 'TahfidzSetor',
    component: () => import('@/views/user/tahfidz/TahfidzSetorView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/monitoring-tahfidz/pengaturan',
    name: 'TahfidzAdmin',
    component: () => import('@/views/tahfidz/TahfidzAdminView.vue'),
    meta: { requiresAuth: true, role: 'super_admin' }
  },
  {
    path: '/monitoring-tahfidz',
    name: 'TahfidzMonitor',
    component: () => import('@/views/tahfidz/TahfidzMonitorView.vue'),
    meta: { requiresAuth: true, role: ['admin', 'super_admin'] }
  },
  {
    path: '/tahfidz/simak',
    name: 'TahfidzSimak',
    component: () => import('@/views/user/tahfidz/TahfidzSimakView.vue'),
    meta: { requiresAuth: true, role: ['user', 'admin'] }
  },
  {
    path: '/tahfidz/sesi/:id',
    name: 'TahfidzSession',
    component: () => import('@/views/user/tahfidz/TahfidzSessionView.vue'),
    meta: { requiresAuth: true, role: ['user', 'admin'] }
  },
  {
    path: '/tahfidz/riwayat',
    name: 'TahfidzHistory',
    component: () => import('@/views/user/tahfidz/TahfidzHistoryView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/beranda',
    name: 'Beranda',
    component: () => import('@/views/admin/BerandaView.vue'),
    meta: { requiresAuth: true, role: 'admin' }
  },
  {
    path: '/scan-absen',
    name: 'ScanAbsen',
    component: () => import('@/views/admin/ScanAbsenView.vue'),
    meta: { requiresAuth: true, role: 'admin' }
  },
  {
    path: '/tambah-anggota',
    name: 'TambahAnggota',
    component: () => import('@/views/admin/TambahAnggotaView.vue'),
    meta: { requiresAuth: true, role: 'admin' }
  },
  {
    path: '/anggota-saya',
    name: 'AnggotaSaya',
    component: () => import('@/views/admin/AnggotaSayaView.vue'),
    meta: { requiresAuth: true, role: 'admin' }
  },
  {
    path: '/riwayat-sesi',
    name: 'RiwayatSesi',
    component: () => import('@/views/admin/RiwayatSesiView.vue'),
    meta: { requiresAuth: true, role: 'admin' }
  },
  {
    path: '/monitoring-amalan',
    name: 'MonitoringAmalan',
    component: () => import('@/views/admin/MonitoringAmalanView.vue'),
    meta: { requiresAuth: true, role: ['admin', 'super_admin'] }
  },
  {
    path: '/monitoring-amalan/:userId',
    name: 'DetailAmalanUser',
    component: () => import('@/views/admin/DetailAmalanUserView.vue'),
    meta: { requiresAuth: true, role: ['admin', 'super_admin'] }
  },
  {
    path: '/dashboard',
    name: 'Dashboard',
    component: () => import('@/views/super-admin/DashboardView.vue'),
    meta: { requiresAuth: true, role: 'super_admin' }
  },
  {
    path: '/dashboard/murabbi',
    name: 'KelolaMurabbi',
    component: () => import('@/views/super-admin/KelolaMurabbiView.vue'),
    meta: { requiresAuth: true, role: 'super_admin' }
  },
  {
    path: '/dashboard/kelompok',
    name: 'KelolaKelompok',
    component: () => import('@/views/super-admin/KelolaKelompokView.vue'),
    meta: { requiresAuth: true, role: 'super_admin' }
  },
  {
    path: '/dashboard/akun',
    name: 'KelolaAkun',
    component: () => import('@/views/super-admin/KelolaAkunView.vue'),
    meta: { requiresAuth: true, role: 'super_admin' }
  },
  {
    path: '/dashboard/approval',
    name: 'ApprovalAnggota',
    component: () => import('@/views/super-admin/ApprovalAnggotaView.vue'),
    meta: { requiresAuth: true, role: 'super_admin' }
  },
  {
    path: '/dashboard/laporan',
    name: 'Laporan',
    component: () => import('@/views/super-admin/LaporanView.vue'),
    meta: { requiresAuth: true, role: 'super_admin' }
  },
  {
    path: '/dashboard/pengaturan',
    name: 'Pengaturan',
    component: () => import('@/views/super-admin/PengaturanView.vue'),
    meta: { requiresAuth: true, role: 'super_admin' }
  },
  {
    path: '/dashboard/asa',
    name: 'PengaturanASA',
    component: () => import('@/views/super-admin/PengaturanASAView.vue'),
    meta: { requiresAuth: true, role: 'super_admin' }
  },
  {
    path: '/dashboard/penilaian',
    name: 'DashboardPenilaian',
    component: () => import('@/views/super-admin/DashboardPenilaianView.vue'),
    meta: { requiresAuth: true, role: 'super_admin' }
  },
  {
    path: '/penilaian',
    name: 'DaftarPenilaian',
    component: () => import('@/views/admin/DaftarPenilaianView.vue'),
    meta: { requiresAuth: true, role: 'admin' }
  },
  {
    path: '/penilaian/tambah',
    name: 'TambahPenilaian',
    component: () => import('@/views/admin/FormPenilaianView.vue'),
    meta: { requiresAuth: true, role: 'admin' }
  },
  {
    path: '/penilaian/tambah/:userId',
    name: 'EditPenilaian',
    component: () => import('@/views/admin/FormPenilaianView.vue'),
    meta: { requiresAuth: true, role: 'admin' }
  },
  {
    path: '/riwayat-penilaian',
    name: 'RiwayatPenilaian',
    component: () => import('@/views/user/RiwayatPenilaianView.vue'),
    meta: { requiresAuth: true, role: 'user' }
  },
  {
    path: '/:pathMatch(.*)*',
    name: 'NotFound',
    component: () => import('@/views/NotFoundView.vue')
  }
]

const router = createRouter({
  history: createWebHistory(),
  routes
})

router.beforeEach(async (to, from, next) => {
  const authStore = useAuthStore()

  if (authStore.loading) {
    await new Promise(resolve => {
      const unwatch = authStore.$subscribe(() => {
        if (!authStore.loading) { unwatch(); resolve() }
      })
      if (!authStore.loading) { unwatch(); resolve() }
    })
  }

  if (to.meta.requiresAuth && !authStore.user) {
    return next('/login')
  }

  if (authStore.user) {
    const profile = authStore.profile

    const redirectMap = {
      user: '/qr-saya',
      admin: '/beranda',
      super_admin: '/dashboard'
    }

    if (!profile) {
      return to.path === '/login' ? next() : next('/login')
    }

    if (profile.status_akun === 'pending') {
      if (to.path !== '/pending' && to.path !== '/login' && to.path !== '/register') {
        return next('/pending')
      }
      return next()
    }

    if (profile.status_akun === 'nonaktif') {
      await supabase.auth.signOut()
      return next('/login')
    }

    if (to.path === '/login' || to.path === '/register' || to.path === '/pending') {
      return next(redirectMap[profile.role] || '/login')
    }

    if (to.meta.role) {
      const allowedRoles = Array.isArray(to.meta.role) ? to.meta.role : [to.meta.role]
      if (!allowedRoles.includes(profile.role)) {
        return next(redirectMap[profile.role] || '/login')
      }
    }
  }

  next()
})

export default router
