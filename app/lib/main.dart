  import 'package:cloud_firestore/cloud_firestore.dart';
  import 'package:firebase_auth/firebase_auth.dart';
  import 'package:firebase_core/firebase_core.dart';
  import 'package:flutter/material.dart';
  
  import 'firebase_options.dart';

  Future<void> main() async {
    WidgetsFlutterBinding.ensureInitialized();
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    runApp(const AntiCerdasApp());
  }

  class AntiCerdasApp extends StatelessWidget {
    const AntiCerdasApp({super.key});

    @override
    Widget build(BuildContext context) {
      return MaterialApp(
        title: 'AntiCerdas',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF174477),
            brightness: Brightness.light,
          ),
          scaffoldBackgroundColor: const Color(0xFFF4F7FC),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Color(0xFFDCE4F0)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Color(0xFF174477), width: 1.5),
            ),
          ),
        ),
        home: const AuthGate(),
      );
    }
  }

  class AppUser {
    final String uid;
    final String name;
    final String email;
    final String role;
    final String status;

    const AppUser({
      required this.uid,
      required this.name,
      required this.email,
      required this.role,
      required this.status,
    });

    factory AppUser.fromMap(String uid, Map<String, dynamic> data) {
    return AppUser(
      uid: uid,
      name: (data['nama'] ?? 'Pengguna').toString().trim(),
      email: (data['email'] ?? '').toString().trim(),
      role: (data['role'] ?? 'customer')
          .toString()
          .trim()
          .toLowerCase(),
      status: (data['status'] ?? 'pending')
          .toString()
          .trim()
          .toLowerCase(),
    );
  }
  }

  class AuthService {
    final _auth = FirebaseAuth.instance;
    final _db = FirebaseFirestore.instance;

    Future<void> register({
      required String name,
      required String email,
      required String password,
      required String role,
    }) async {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user;
      if (user == null) throw Exception('Akun Firebase gagal dibuat.');

      await _db.collection('users').doc(user.uid).set({
        'uid': user.uid,
        'nama': name.trim(),
        'email': email.trim().toLowerCase(),
        'role': role,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    Future<void> login({
      required String email,
      required String password,
    }) async {
      await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    }

    Future<void> logout() => _auth.signOut();

    Stream<DocumentSnapshot<Map<String, dynamic>>> userDocument(String uid) {
      return _db.collection('users').doc(uid).snapshots();
    }

    Stream<QuerySnapshot<Map<String, dynamic>>> allUsers() {
      return _db.collection('users').orderBy('createdAt', descending: true).snapshots();
    }
    Stream<QuerySnapshot<Map<String, dynamic>>> activePlaces() {
      return _db
        .collection('places')
        .where('status', isEqualTo: 'active')
        .snapshots();
    }
    Future<void> changeUserStatus(String uid, String status) async {
      await _db.collection('users').doc(uid).update({
        'status': status,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
  }

  class AuthGate extends StatelessWidget {
    const AuthGate({super.key});

    @override
    Widget build(BuildContext context) {
      return StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, authSnapshot) {
          if (authSnapshot.connectionState == ConnectionState.waiting) {
            return const LoadingPage();
          }
          final firebaseUser = authSnapshot.data;
          if (firebaseUser == null) return const LoginPage();

          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: AuthService().userDocument(firebaseUser.uid),
            builder: (context, profileSnapshot) {
              if (profileSnapshot.connectionState == ConnectionState.waiting) {
                return const LoadingPage();
              }
              if (profileSnapshot.hasError) {
                return InfoPage(
                  title: 'Gagal memuat profil',
                  message: 'Periksa koneksi internet dan aturan Firestore.',
                  actionText: 'Keluar',
                  onAction: () => AuthService().logout(),
                );
              }
              if (!profileSnapshot.hasData || !profileSnapshot.data!.exists) {
                return InfoPage(
                  title: 'Profil belum tersedia',
                  message: 'Akun autentikasi ditemukan, tetapi dokumen profil tidak ada. Hubungi admin.',
                  actionText: 'Keluar',
                  onAction: () => AuthService().logout(),
                );
              }

              final data = profileSnapshot.data!.data()!;
              final appUser = AppUser.fromMap(firebaseUser.uid, data);

              if (appUser.status == 'pending') {
                return StatusPage(
                  title: 'Menunggu Verifikasi',
                  message: 'Pendaftaran berhasil. Akun kamu sedang menunggu persetujuan Admin Platform.',
                  status: appUser.status,
                );
              }
              if (appUser.status == 'rejected') {
                return StatusPage(
                  title: 'Verifikasi Ditolak',
                  message: 'Akun belum disetujui. Silakan hubungi Admin Platform untuk informasi lebih lanjut.',
                  status: appUser.status,
                  showLogout: true,
                );
              }
              if (appUser.status == 'suspended') {
                return StatusPage(
                  title: 'Akun Dinonaktifkan',
                  message: 'Akses akun ini sedang dinonaktifkan oleh Admin Platform.',
                  status: appUser.status,
                  showLogout: true,
                );
              }
              if (appUser.status != 'active' && appUser.status != 'approved') {
                return StatusPage(
                  title: 'Status Tidak Dikenal',
                  message: 'Status akun tidak dikenali. Hubungi Admin Platform.',
                  status: appUser.status,
                  showLogout: true,
                );
              }

              switch (appUser.role) {
                case 'customer':
                  return CustomerHomePage(user: appUser);
                case 'pemilik_tempat':
                  return RoleDashboard(user: appUser, role: 'Pemilik Tempat');
                case 'petugas':
                  return RoleDashboard(user: appUser, role: 'Petugas');
                case 'admin':
                  return AdminDashboard(user: appUser);
                default:
                  return StatusPage(
                    title: 'Role Tidak Dikenal',
                    message: 'Role akun belum dikonfigurasi dengan benar. Hubungi Admin.',
                    status: appUser.role,
                    showLogout: true,
                  );
              }
            },
          );
        },
      );
    }
  }

  class LoginPage extends StatefulWidget {
    const LoginPage({super.key});

    @override
    State<LoginPage> createState() => _LoginPageState();
  }

  class _LoginPageState extends State<LoginPage> {
    final _formKey = GlobalKey<FormState>();
    final _email = TextEditingController();
    final _password = TextEditingController();
    bool _loading = false;
    bool _hidePassword = true;

    @override
    void dispose() {
      _email.dispose();
      _password.dispose();
      super.dispose();
    }

    Future<void> _login() async {
      if (!_formKey.currentState!.validate()) return;
      setState(() => _loading = true);
      try {
        await AuthService().login(email: _email.text, password: _password.text);
      } on FirebaseAuthException catch (e) {
        _showError(authError(e.code));
      } catch (e) {
        _showError('Login gagal: $e');
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    }

    void _showError(String message) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }

    @override
    Widget build(BuildContext context) {
      return AuthScaffold(
        title: 'Selamat Datang',
        subtitle: 'Masuk ke akun AntiCerdas kamu',
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const FieldLabel('Email'),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  hintText: 'nama@email.com',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return 'Email wajib diisi';
                  if (!v.contains('@')) return 'Format email tidak valid';
                  return null;
                },
              ),
              const SizedBox(height: 16),
              const FieldLabel('Password'),
              TextFormField(
                controller: _password,
                obscureText: _hidePassword,
                decoration: InputDecoration(
                  hintText: 'Masukkan password',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _hidePassword = !_hidePassword),
                    icon: Icon(_hidePassword ? Icons.visibility : Icons.visibility_off),
                  ),
                ),
                validator: (v) => (v == null || v.isEmpty) ? 'Password wajib diisi' : null,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _loading ? null : _login,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: _loading
                      ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Login'),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RegisterPage())),
                child: const Text('Belum punya akun? Registrasi'),
              ),
            ],
          ),
        ),
      );
    }
  }

  class RegisterPage extends StatefulWidget {
    const RegisterPage({super.key});

    @override
    State<RegisterPage> createState() => _RegisterPageState();
  }

  class _RegisterPageState extends State<RegisterPage> {
    final _formKey = GlobalKey<FormState>();
    final _name = TextEditingController();
    final _email = TextEditingController();
    final _password = TextEditingController();
    String _role = 'customer';
    bool _loading = false;
    bool _hidePassword = true;

    @override
    void dispose() {
      _name.dispose();
      _email.dispose();
      _password.dispose();
      super.dispose();
    }

    Future<void> _register() async {
      if (!_formKey.currentState!.validate()) return;
      setState(() => _loading = true);
      try {
        await AuthService().register(
          name: _name.text,
          email: _email.text,
          password: _password.text,
          role: _role,
        );
        // AuthGate akan otomatis menampilkan status Pending.
      } on FirebaseAuthException catch (e) {
        _showError(authError(e.code));
      } catch (e) {
        _showError('Registrasi gagal: $e');
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    }

    void _showError(String message) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }

    @override
    Widget build(BuildContext context) {
      return AuthScaffold(
        title: 'Buat Akun',
        subtitle: 'Daftar untuk mulai menggunakan AntiCerdas',
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const FieldLabel('Nama Lengkap'),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  hintText: 'Masukkan nama lengkap',
                  prefixIcon: Icon(Icons.person_outline),
                ),
                validator: (v) => (v == null || v.trim().length < 2) ? 'Nama minimal 2 karakter' : null,
              ),
              const SizedBox(height: 14),
              const FieldLabel('Email'),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  hintText: 'nama@email.com',
                  prefixIcon: Icon(Icons.email_outlined),
                ),
                validator: (v) {
                  if (v == null || !v.contains('@')) return 'Masukkan email yang valid';
                  return null;
                },
              ),
              const SizedBox(height: 14),
              const FieldLabel('Password'),
              TextFormField(
                controller: _password,
                obscureText: _hidePassword,
                decoration: InputDecoration(
                  hintText: 'Minimal 6 karakter',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _hidePassword = !_hidePassword),
                    icon: Icon(_hidePassword ? Icons.visibility : Icons.visibility_off),
                  ),
                ),
                validator: (v) => (v == null || v.length < 6) ? 'Password minimal 6 karakter' : null,
              ),
              const SizedBox(height: 14),
              const FieldLabel('Jenis Akun'),
              DropdownButtonFormField<String>(
                initialValue: _role,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.badge_outlined)),
                items: const [
                  DropdownMenuItem(value: 'customer', child: Text('Customer')),
                  DropdownMenuItem(value: 'pemilik_tempat', child: Text('Pemilik Tempat')),
                  DropdownMenuItem(value: 'petugas', child: Text('Petugas')),
                ],
                onChanged: (value) => setState(() => _role = value ?? 'customer'),
              ),
              const SizedBox(height: 8),
              const Text(
                'Akun baru otomatis berstatus Pending dan harus diverifikasi Admin Platform. Akun Admin dibuat secara khusus oleh pengelola.',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 22),
              FilledButton(
                onPressed: _loading ? null : _register,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: _loading
                      ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Registrasi'),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Sudah punya akun? Login'),
              ),
            ],
          ),
        ),
      );
    }
  }

  class AdminDashboard extends StatelessWidget {
    final AppUser user;
    const AdminDashboard({super.key, required this.user});

    @override
    Widget build(BuildContext context) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Admin Platform'),
          actions: [
            IconButton(
              tooltip: 'Logout',
              onPressed: () => AuthService().logout(),
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: AuthService().allUsers(),
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Center(child: Text('Gagal memuat data pengguna.'));
            if (!snapshot.hasData) return const LoadingPage();
            final docs = snapshot.data!.docs;
            final pending = docs.where((d) => d.data()['status'] == 'pending').length;

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                WelcomeCard(name: user.name, subtitle: 'Kelola pengguna dan verifikasi akun'),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(child: StatCard(title: 'Total Pengguna', value: '${docs.length}', icon: Icons.people)),
                    const SizedBox(width: 12),
                    Expanded(child: StatCard(title: 'Menunggu', value: '$pending', icon: Icons.hourglass_top)),
                  ],
                ),
                const SizedBox(height: 22),
                const Text('Manajemen Pengguna', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                if (docs.isEmpty) const Text('Belum ada pengguna.'),
                ...docs.map((doc) {
                  final data = doc.data();
                  final appUser = AppUser.fromMap(doc.id, data);
                  if (appUser.uid == user.uid) return const SizedBox.shrink();
                  return UserAdminTile(appUser: appUser);
                }),
              ],
            );
          },
        ),
      );
    }
  }

  class UserAdminTile extends StatelessWidget {
    final AppUser appUser;
    const UserAdminTile({super.key, required this.appUser});

    @override
    Widget build(BuildContext context) {
      final statusColor = switch (appUser.status) {
        'active' => Colors.green,
        'rejected' => Colors.red,
        'suspended' => Colors.grey,
        _ => Colors.orange,
      };
      return Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(appUser.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 3),
              Text(appUser.email),
              const SizedBox(height: 7),
              Wrap(
                spacing: 8,
                children: [
                  Chip(label: Text(appUser.role)),
                  Chip(
                    label: Text(appUser.status.toUpperCase()),
                    backgroundColor: statusColor.withValues(alpha: 0.12),
                    side: BorderSide.none,
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (appUser.status != 'active')
                    TextButton.icon(
                      onPressed: () => _change(context, appUser.uid, 'active'),
                      icon: const Icon(Icons.check_circle_outline),
                      label: const Text('Aktifkan'),
                    ),
                  if (appUser.status != 'rejected')
                    TextButton.icon(
                      onPressed: () => _change(context, appUser.uid, 'rejected'),
                      icon: const Icon(Icons.cancel_outlined),
                      label: const Text('Tolak'),
                    ),
                  if (appUser.status != 'suspended')
                    TextButton.icon(
                      onPressed: () => _change(context, appUser.uid, 'suspended'),
                      icon: const Icon(Icons.block),
                      label: const Text('Suspend'),
                    ),
                  if (appUser.status != 'pending')
                    TextButton.icon(
                      onPressed: () => _change(context, appUser.uid, 'pending'),
                      icon: const Icon(Icons.hourglass_empty),
                      label: const Text('Pending'),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    Future<void> _change(BuildContext context, String uid, String status) async {
      try {
        await AuthService().changeUserStatus(uid, status);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Status akun diubah menjadi $status')),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Gagal mengubah status: $e')),
          );
        }
      }
    }
  }
  class CustomerHomePage extends StatefulWidget {
  final AppUser user;

  const CustomerHomePage({
    super.key,
    required this.user,
  });

  @override
  State<CustomerHomePage> createState() => _CustomerHomePageState();
}

class _CustomerHomePageState extends State<CustomerHomePage> {
  final TextEditingController _searchController = TextEditingController();
  String? _selectedCategory;
  final List<Map<String, dynamic>> _categories = [
    {
      'title': 'Makanan & Minuman',
      'subtitle': 'Restoran, kafe, bar',
      'icon': Icons.restaurant,
      'color': const Color(0xFFFFF0D8),
      'iconColor': const Color(0xFFB87924),
    },
    {
      'title': 'Kesehatan',
      'subtitle': 'Klinik, apotek, rumah sakit',
      'icon': Icons.medical_services_outlined,
      'color': const Color(0xFFDDF8EE),
      'iconColor': const Color(0xFF249875),
    },
    {
      'title': 'Hiburan',
      'subtitle': 'Arcade, karaoke, bioskop',
      'icon': Icons.sports_esports_outlined,
      'color': const Color(0xFFF0E5FF),
      'iconColor': const Color(0xFF8855B5),
    },
  ];


  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F9FC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        leading: Builder(
          builder: (context) => IconButton(
            icon: const Icon(Icons.menu),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'ANTICERDAS',
              style: TextStyle(
                fontSize: 10,
                letterSpacing: 2,
                color: Color(0xFF8491A5),
                fontWeight: FontWeight.bold,
              ),
            ),
            const Text(
              'Beranda pelanggan',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: Color(0xFF263449),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () => _showMessage(
              'Fitur notifikasi akan dikembangkan berikutnya.',
            ),
            icon: const Icon(Icons.notifications_none),
          ),
          const SizedBox(width: 8),
        ],
      ),

      drawer: Drawer(
        child: SafeArea(
          child: Column(
            children: [
              UserAccountsDrawerHeader(
                decoration: const BoxDecoration(
                  color: Color(0xFF20469C),
                ),
                accountName: Text(widget.user.name),
                accountEmail: Text(widget.user.email),
                currentAccountPicture: const CircleAvatar(
                  backgroundColor: Colors.white,
                  child: Icon(
                    Icons.person,
                    color: Color(0xFF20469C),
                    size: 32,
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.home_outlined),
                title: const Text('Beranda'),
                onTap: () => Navigator.pop(context),
              ),
              ListTile(
                leading: const Icon(Icons.confirmation_number_outlined),
                title: const Text('Antrean Saya'),
                onTap: () {
                  Navigator.pop(context);
                  _showMessage('Halaman Antrean Saya akan dibuat berikutnya.');
                },
              ),
              ListTile(
                leading: const Icon(Icons.history),
                title: const Text('Riwayat'),
                onTap: () {
                  Navigator.pop(context);
                  _showMessage('Halaman Riwayat akan dibuat berikutnya.');
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.logout, color: Colors.red),
                title: const Text('Keluar'),
                onTap: () => AuthService().logout(),
              ),
            ],
          ),
        ),
      ),

      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
  stream: AuthService().activePlaces(),
  builder: (context, snapshot) {
    if (snapshot.hasError) {
      return const Center(
        child: Text('Gagal memuat tempat.'),
      );
    }

    if (snapshot.connectionState == ConnectionState.waiting) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    final places = snapshot.data?.docs ?? [];
    final keyword = _searchController.text.trim().toLowerCase();

    final filteredPlaces = places.where((doc) {
      final data = doc.data();
      final name = (data['name'] ?? '').toString();
      final category = (data['category'] ?? '').toString();

      final matchesSearch =
          name.toLowerCase().contains(keyword) ||
          category.toLowerCase().contains(keyword);

      final matchesCategory = _selectedCategory == null ||
          category == _selectedCategory;

      return matchesSearch && matchesCategory;
    }).toList();

    return SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 650),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
              children: [
                // LOKASI
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'LOKASI ANDA',
                            style: TextStyle(
                              fontSize: 10,
                              letterSpacing: 1.5,
                              color: Color(0xFF8491A5),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 7),
                          InkWell(
                            onTap: () => _showMessage(
                              'Pemilihan lokasi akan dikembangkan berikutnya.',
                            ),
                            child: const Row(
                              children: [
                                Icon(
                                  Icons.location_on_outlined,
                                  color: Color(0xFF20469C),
                                ),
                                SizedBox(width: 6),
                                Text(
                                  'Pilih lokasi',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Icon(Icons.keyboard_arrow_down),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    CircleAvatar(
                      radius: 23,
                      backgroundColor: const Color(0xFFE5ECFF),
                      child: Text(
                        widget.user.name.isNotEmpty
                            ? widget.user.name[0].toUpperCase()
                            : 'C',
                        style: const TextStyle(
                          color: Color(0xFF20469C),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // PENCARIAN
                TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Cari tempat atau layanan...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      onPressed: () => _showMessage(
                        'Filter pencarian akan dikembangkan berikutnya.',
                      ),
                      icon: const Icon(Icons.tune),
                    ),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(
                        color: Color(0xFFE5EAF1),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(
                        color: Color(0xFFE5EAF1),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 22),

                // BANNER
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFF193F99),
                        Color(0xFF245AC0),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                'Halo, ${widget.user.name}!',
                                style: const TextStyle(
                                  color: Color(0xFF20469C),
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Antre tanpa\nbuang waktu.',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 27,
                                height: 1.2,
                                fontWeight: FontWeight.w300,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Temukan layanan terbaik di dekatmu.',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 105,
                        height: 105,
                        decoration: const BoxDecoration(
                          color: Color(0xFF42B9E9),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.confirmation_number_outlined,
                          size: 48,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 30),

                // KATEGORI
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Pilih Kategori Layanan',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _selectedCategory = null;
                        });
                      },
                      child: const Text('Lihat semua'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                ..._categories.map((category) {
                  return Card(
                    color: Colors.white,
                    elevation: 0.5,
                    margin: const EdgeInsets.only(bottom: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(17),
                      side: const BorderSide(
                        color: Color(0xFFEDF0F5),
                      ),
                    ),
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 9,
                      ),
                      leading: Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          color: category['color'] as Color,
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Icon(
                          category['icon'] as IconData,
                          color: category['iconColor'] as Color,
                          size: 27,
                        ),
                      ),
                      title: Text(
                        category['title'] as String,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      subtitle: Text(
                        category['subtitle'] as String,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
                      ),
                      trailing: const Icon(
                        Icons.arrow_forward_ios,
                        size: 17,
                        color: Colors.grey,
                      ),
                      onTap: () {
                        setState(() {
                           _selectedCategory = category['title'] as String;
                        });
                      },
                    ),
                  );
                }),

                const SizedBox(height: 22),

                // ANTREAN AKTIF
                const Text(
                  'DI SEKITARMU',
                  style: TextStyle(
                    fontSize: 10,
                    letterSpacing: 1.5,
                    color: Color(0xFF8491A5),
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Antrean Aktif',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),

                if (filteredPlaces.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(
                      'Tempat tidak ditemukan.',
                      textAlign: TextAlign.center,
                    ),
                  ),

                ...filteredPlaces.map((doc) {
                  final place = doc.data();

                  final name = (place['name'] ?? 'Tanpa nama').toString();
                  final location = (place['location'] ?? '-').toString();
                  final queueCount = (place['queueCount'] ?? 0).toString();
                  final currentNumber =
                    (place['currentNumber'] ?? '-').toString();

                  return Card(
                  color: Colors.white,
                  elevation: 0.5,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(17),
                    side: const BorderSide(
                      color: Color(0xFFEDF0F5),
                    ),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(13),
                    leading: Container(
                      width: 55,
                      height: 55,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF2DF),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: const Icon(
                        Icons.local_cafe_outlined,
                        color: Color(0xFF956B43),
                        size: 28,
                      ),
                    ),
                    title: Text(
                      name,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      '$location · Nomor berjalan $currentNumber',
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'Rame',
                          style: TextStyle(
                            color: Color(0xFF9A721E),
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          '$queueCount antrean',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => DetailPlacePage(
                            placeId: doc.id,
                            place: place,
                          ),
                        ),
                      );
                    },
                  ),
                );
              }),

              const SizedBox(height: 20),
                              const Center(
                                child: Text(
                                  'AntiCerdas · Antre lebih mudah',
                                  style: TextStyle(
                                    color: Colors.black38,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                   },
                  ),
                );
                  }
                }
  class DetailPlacePage extends StatelessWidget {
  final String placeId;
  final Map<String, dynamic> place;

  const DetailPlacePage({
    super.key,
    required this.placeId,
    required this.place,
  });

  Future<void> _takeQueue(BuildContext context) async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Silakan login terlebih dahulu.'),
        ),
      );
      return;
    }

    try {
      final db = FirebaseFirestore.instance;

      final placeRef = db.collection('places').doc(placeId);

      // Satu dokumen antrean aktif untuk setiap pengguna
      // pada setiap tempat.
      final queueRef = db
          .collection('queues')
          .doc('${placeId}_${user.uid}');

      final result = await db.runTransaction<Map<String, dynamic>>(
        (transaction) async {
          // Semua pembacaan dilakukan sebelum penulisan.
          final placeSnapshot = await transaction.get(placeRef);
          final queueSnapshot = await transaction.get(queueRef);

          if (!placeSnapshot.exists) {
            throw Exception('Tempat tidak ditemukan.');
          }

          final placeData = placeSnapshot.data()!;

          if (placeData['status'] != 'active') {
            throw Exception('Tempat ini sedang tidak aktif.');
          }

          // Cegah pengguna mengambil antrean aktif dua kali.
          if (queueSnapshot.exists &&
              queueSnapshot.data()?['status'] == 'waiting') {
            return {
              'ticketNumber':
                  queueSnapshot.data()?['ticketNumber'] ?? '-',
              'alreadyExists': true,
            };
          }

          final currentNumber =
              (placeData['currentNumber'] ?? 'A-000').toString();

          final storedLastNumber = placeData['lastQueueNumber'];

          int lastNumber;

          if (storedLastNumber is num) {
            lastNumber = storedLastNumber.toInt();
          } else {
            final match = RegExp(r'(\d+)$').firstMatch(currentNumber);
            lastNumber =
                match != null ? int.parse(match.group(1)!) : 0;
          }

          if (lastNumber < 0) {
            lastNumber = 0;
          }

          final nextNumber = lastNumber + 1;

          final prefixMatch =
              RegExp(r'^([A-Za-z-]*)\d+$').firstMatch(currentNumber);

          final prefix = prefixMatch?.group(1) ?? 'A-';

          final ticketNumber =
              '$prefix${nextNumber.toString().padLeft(3, '0')}';

          final oldQueueCount = placeData['queueCount'];
          final queueCount =
              oldQueueCount is num ? oldQueueCount.toInt() : 0;

          // Perbarui nomor terakhir dan jumlah antrean.
          transaction.update(placeRef, {
            'lastQueueNumber': nextNumber,
            'queueCount': queueCount + 1,
          });

          // Simpan dokumen antrean pelanggan.
          transaction.set(queueRef, {
            'placeId': placeId,
            'userId': user.uid,
            'customerEmail': user.email ?? '',
            'ticketNumber': ticketNumber,
            'sequence': nextNumber,
            'status': 'waiting',
            'createdAt': FieldValue.serverTimestamp(),
          });

          return {
            'ticketNumber': ticketNumber,
            'alreadyExists': false,
          };
        },
      );

      if (!context.mounted) return;

      final ticketNumber = result['ticketNumber'] ?? '-';
      final alreadyExists = result['alreadyExists'] == true;

      showDialog(
        context: context,
        builder: (dialogContext) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: Text(
            alreadyExists
                ? 'Antrean Sudah Ada'
                : 'Antrean Berhasil Diambil!',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.confirmation_number_outlined,
                size: 55,
                color: Color(0xFF174477),
              ),
              const SizedBox(height: 15),
              const Text('Nomor antrean kamu'),
              const SizedBox(height: 8),
              Text(
                ticketNumber.toString(),
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF174477),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                alreadyExists
                    ? 'Kamu masih memiliki antrean aktif di tempat ini.'
                    : 'Silakan tunggu hingga nomor kamu dipanggil.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
              },
              child: const Text('Tutup'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Gagal mengambil antrean: ${e.toString()}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = (place['name'] ?? 'Tanpa nama').toString();
    final category = (place['category'] ?? '-').toString();
    final location = (place['location'] ?? '-').toString();
    final currentNumber =
        (place['currentNumber'] ?? '-').toString();
    final queueCount = place['queueCount'] ?? 0;

    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FA),
      appBar: AppBar(
        title: const Text('Detail Tempat'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Container(
            height: 170,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF2DF),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Icon(
              Icons.storefront_outlined,
              size: 75,
              color: Color(0xFF956B43),
            ),
          ),
          const SizedBox(height: 22),
          Text(
            name,
            style: const TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            category,
            style: const TextStyle(
              color: Color(0xFF956B43),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(
                Icons.location_on_outlined,
                size: 18,
                color: Colors.black54,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  location,
                  style: const TextStyle(
                    color: Colors.black54,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 25),
          Card(
            color: Colors.white,
            elevation: 0.5,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(17),
              side: const BorderSide(
                color: Color(0xFFEDF0F5),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Informasi Antrean',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Nomor yang sedang dilayani',
                    style: TextStyle(color: Colors.black54),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    currentNumber,
                    style: const TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF174477),
                    ),
                  ),
                  const Divider(height: 28),
                  const Text(
                    'Jumlah antrean',
                    style: TextStyle(color: Colors.black54),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '$queueCount orang',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 25),
          SizedBox(
            height: 52,
            child: ElevatedButton(
              onPressed: () => _takeQueue(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF174477),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text(
                'Ambil Antrean',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
  class RoleDashboard extends StatelessWidget {
    final AppUser user;
    final String role;
    const RoleDashboard({super.key, required this.user, required this.role});

    List<FeatureItem> get features {
      switch (user.role) {
        case 'customer':
          return const [
            FeatureItem(Icons.search, 'Cari Tempat', 'Temukan tempat dan layanan'),
            FeatureItem(Icons.confirmation_number_outlined, 'Ambil Antrean', 'Ambil nomor antrean'),
            FeatureItem(Icons.track_changes, 'Pantau Status', 'Pantau antrean berjalan'),
            FeatureItem(Icons.history, 'Riwayat', 'Lihat riwayat layanan'),
          ];
        case 'pemilik_tempat':
          return const [
            FeatureItem(Icons.store, 'Kelola Tempat', 'Atur informasi tempat'),
            FeatureItem(Icons.miscellaneous_services, 'Kelola Layanan', 'Atur daftar layanan'),
            FeatureItem(Icons.badge, 'Kelola Petugas', 'Atur petugas tempat'),
            FeatureItem(Icons.bar_chart, 'Laporan', 'Lihat laporan aktivitas'),
          ];
        default:
          return const [
            FeatureItem(Icons.queue, 'Lihat Antrean', 'Lihat antrean pelanggan'),
            FeatureItem(Icons.notifications_active, 'Panggil Antrean', 'Panggil nomor berikutnya'),
            FeatureItem(Icons.work_outline, 'Proses Layanan', 'Proses layanan pelanggan'),
            FeatureItem(Icons.check_circle_outline, 'Selesaikan', 'Tandai layanan selesai'),
          ];
      }
    }

    @override
    Widget build(BuildContext context) {
      return Scaffold(
        appBar: AppBar(
          title: Text('Dashboard $role'),
          actions: [
            IconButton(
              tooltip: 'Logout',
              onPressed: () => AuthService().logout(),
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            WelcomeCard(name: user.name, subtitle: 'Selamat datang di AntiCerdas'),
            const SizedBox(height: 22),
            Text('Fitur $role', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            ...features.map((feature) => Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: const Color(0xFFE8F0FC),
                  child: Icon(feature.icon, color: const Color(0xFF174477)),
                ),
                title: Text(feature.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(feature.description),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Modul ${feature.title} akan dikembangkan berikutnya.')),
                  );
                },
              ),
            )),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(Icons.account_circle_outlined),
                title: Text(user.name),
                subtitle: Text('${user.email}\nRole: ${user.role}'),
                isThreeLine: true,
              ),
            ),
          ],
        ),
      );
    }
  }

  class FeatureItem {
    final IconData icon;
    final String title;
    final String description;
    const FeatureItem(this.icon, this.title, this.description);
  }

  class StatusPage extends StatelessWidget {
    final String title;
    final String message;
    final String status;
    final bool showLogout;

    const StatusPage({
      super.key,
      required this.title,
      required this.message,
      required this.status,
      this.showLogout = false,
    });

    @override
    Widget build(BuildContext context) {
      final color = status == 'active' ? Colors.green : (status == 'rejected' || status == 'suspended' ? Colors.red : Colors.orange);
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(26),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.verified_user_outlined, size: 58, color: color),
                    const SizedBox(height: 14),
                    Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),
                    Text(message, textAlign: TextAlign.center),
                    const SizedBox(height: 18),
                    if (showLogout)
                      FilledButton.tonal(
                        onPressed: () => AuthService().logout(),
                        child: const Text('Logout'),
                      )
                    else
                      const Text('Halaman ini akan diperbarui otomatis setelah admin mengubah status akun.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
  }

  class InfoPage extends StatelessWidget {
    final String title;
    final String message;
    final String actionText;
    final VoidCallback onAction;
    const InfoPage({super.key, required this.title, required this.message, required this.actionText, required this.onAction});

    @override
    Widget build(BuildContext context) => Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 18),
              FilledButton(onPressed: onAction, child: Text(actionText)),
            ],
          ),
        ),
      ),
    );
  }

  class AuthScaffold extends StatelessWidget {
    final String title;
    final String subtitle;
    final Widget child;
    const AuthScaffold({super.key, required this.title, required this.subtitle, required this.child});

    @override
    Widget build(BuildContext context) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.account_tree_rounded, size: 58, color: Color(0xFF174477)),
                    const SizedBox(height: 8),
                    const Text('AntiCerdas', textAlign: TextAlign.center, style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: Color(0xFF174477))),
                    const SizedBox(height: 28),
                    Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)),
                    const SizedBox(height: 26),
                    Card(
                      elevation: 1,
                      child: Padding(padding: const EdgeInsets.all(20), child: child),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
  }

  class FieldLabel extends StatelessWidget {
    final String text;
    const FieldLabel(this.text, {super.key});
    @override
    Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
    );
  }

  class WelcomeCard extends StatelessWidget {
    final String name;
    final String subtitle;
    const WelcomeCard({super.key, required this.name, required this.subtitle});

    @override
    Widget build(BuildContext context) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF173D70), Color(0xFF2874B9)]),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('AntiCerdas', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text('Halo, $name!', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(subtitle, style: const TextStyle(color: Colors.white70)),
          ],
        ),
      );
    }
  }

  class StatCard extends StatelessWidget {
    final String title;
    final String value;
    final IconData icon;
    const StatCard({super.key, required this.title, required this.value, required this.icon});

    @override
    Widget build(BuildContext context) => Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: const Color(0xFF174477)),
            const SizedBox(height: 10),
            Text(value, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold)),
            Text(title, style: const TextStyle(color: Colors.black54)),
          ],
        ),
      ),
    );
  }

  class LoadingPage extends StatelessWidget {
    const LoadingPage({super.key});
    @override
    Widget build(BuildContext context) => const Scaffold(
      body: Center(child: CircularProgressIndicator()),
    );
  }

  String authError(String code) {
    switch (code) {
      case 'email-already-in-use':
        return 'Email sudah terdaftar.';
      case 'invalid-email':
        return 'Format email tidak valid.';
      case 'weak-password':
        return 'Password terlalu lemah.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Email atau password salah.';
      case 'network-request-failed':
        return 'Koneksi internet bermasalah.';
      case 'too-many-requests':
        return 'Terlalu banyak percobaan. Coba lagi nanti.';
      default:
        return 'Terjadi kesalahan autentikasi: $code';
    }
  }