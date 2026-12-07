import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../extensions/providers/extensions_controller.dart';
import 'streamx_firebase_service.dart';

class StreamXAuthWrapper extends ConsumerStatefulWidget {
  final Widget child;
  const StreamXAuthWrapper({super.key, required this.child});

  @override
  ConsumerState<StreamXAuthWrapper> createState() => _StreamXAuthWrapperState();
}

class _StreamXAuthWrapperState extends ConsumerState<StreamXAuthWrapper> {
  bool _checking = true;
  bool _unlocked = false;
  bool _needsOneTimeSetup = false;
  bool _adminTab = false;
  bool _showAdminDashboard = false;
  bool _busy = false;
  String _status = 'login';
  String _deviceId = '';
  double _setupProgress = 0.0;
  String _setupStep = 'Preparing StreamX Prime Engine...';

  final _nameCtrl = TextEditingController();
  final _adminNameCtrl = TextEditingController(text: 'Tariq');
  final _adminEmailCtrl = TextEditingController(text: 'streamx.prime001@gmail.com');
  final _adminPassCtrl = TextEditingController();

  static const List<String> _defaultRepos = [
    'https://raw.githubusercontent.com/recloudstream/cs-repos/master/repos.json',
    'https://raw.githubusercontent.com/likdev256/likdev256-tamil-providers/master/repo.json',
    'https://raw.githubusercontent.com/redblacktree/redblacktree-cloudstream/builds/repo.json',
    'https://raw.githubusercontent.com/Rowdy-Avenger/Rowdycado-Extensions/builds/repo.json',
    'https://raw.githubusercontent.com/Phisher98/cloudstream-extensions-phisher/builds/repo.json',
    'https://raw.githubusercontent.com/SaurabhKaperwan/CSX/builds/repo.json',
  ];

  @override
  void initState() {
    super.initState();
    _initSession();
  }

  Future<void> _initSession() async {
    final prefs = await SharedPreferences.getInstance();
    _nameCtrl.text = prefs.getString('streamx_user_name') ?? '';
    final res = await StreamXFirebaseService.instance.registerOrCheckUser();
    final setupDone = prefs.getBool('streamx_setup_v2_done') ?? false;
    if (!mounted) return;

    if (res['allowed'] == true) {
      setState(() {
        _unlocked = true;
        _checking = false;
        _deviceId = (res['deviceId'] ?? '').toString();
        _needsOneTimeSetup = !setupDone;
      });
      if (!setupDone) {
        _runOneTimePluginSetup();
      }
    } else {
      setState(() {
        _unlocked = false;
        _checking = false;
        _deviceId = (res['deviceId'] ?? '').toString();
        _status = res['needsLogin'] == true ? 'login' : (res['status'] ?? 'pending').toString();
      });
    }
  }

  Future<void> _runOneTimePluginSetup() async {
    final prefs = await SharedPreferences.getInstance();
    final extCtrl = ref.read(extensionsControllerProvider.notifier);

    for (int i = 0; i < _defaultRepos.length; i++) {
      if (!mounted) return;
      setState(() {
        _setupProgress = (i + 1) / (_defaultRepos.length + 2);
        _setupStep = 'Syncing CloudStream, Stremio & Nuvio Engine (${i + 1}/${_defaultRepos.length})...';
      });
      try {
        await extCtrl.addRepository(_defaultRepos[i]).timeout(const Duration(seconds: 8));
      } catch (_) {}
    }

    if (mounted) {
      setState(() {
        _setupProgress = 0.88;
        _setupStep = 'Installing & Saving All A-to-Z Plugins Permanently...';
      });
    }

    try {
      final st = ref.read(extensionsControllerProvider);
      final toInstall = st.availablePlugins.values.expand((e) => e).take(35).toList();
      if (toInstall.isNotEmpty) {
        await extCtrl.installPlugins(toInstall, quiet: true).timeout(const Duration(seconds: 15));
      }
    } catch (_) {}

    await prefs.setBool('streamx_setup_v2_done', true);
    if (!mounted) return;
    setState(() {
      _setupProgress = 1.0;
      _needsOneTimeSetup = false;
    });
  }

  Future<void> _submitCustomerLogin() async {
    if (_nameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter your Name or Mobile Number')),
      );
      return;
    }
    setState(() => _busy = true);
    final res = await StreamXFirebaseService.instance.registerOrCheckUser(nameInput: _nameCtrl.text);
    final prefs = await SharedPreferences.getInstance();
    final setupDone = prefs.getBool('streamx_setup_v2_done') ?? false;
    if (!mounted) return;
    setState(() {
      _busy = false;
      _deviceId = (res['deviceId'] ?? _deviceId).toString();
      if (res['allowed'] == true) {
        _unlocked = true;
        _needsOneTimeSetup = !setupDone;
        if (!setupDone) _runOneTimePluginSetup();
      } else {
        _status = (res['status'] ?? 'pending').toString();
      }
    });
  }

  Future<void> _submitAdminLogin() async {
    setState(() => _busy = true);
    final ok = await StreamXFirebaseService.instance.loginAsAdmin(
      _adminNameCtrl.text,
      _adminEmailCtrl.text,
      _adminPassCtrl.text,
    );
    final prefs = await SharedPreferences.getInstance();
    final setupDone = prefs.getBool('streamx_setup_v2_done') ?? false;
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      setState(() {
        _unlocked = true;
        _showAdminDashboard = true;
        _needsOneTimeSetup = !setupDone;
      });
      if (!setupDone) _runOneTimePluginSetup();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid Admin Email or Password')),
      );
    }
  }

  Widget _build3DLogo({double size = 94}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(color: Color(0x8800E5FF), blurRadius: 24, spreadRadius: 1),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Image.asset(
          'assets/streamx_logo.png',
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(
            color: const Color(0xFF162244),
            child: const Icon(Icons.play_circle_fill_rounded, color: Color(0xFFFFC400), size: 54),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(
        backgroundColor: Color(0xFF090D1A),
        body: Center(child: CircularProgressIndicator(color: Color(0xFF00E5FF))),
      );
    }

    if (_showAdminDashboard) {
      return StreamXAdminDashboardScreen(
        onClose: () => setState(() => _showAdminDashboard = false),
      );
    }

    if (_unlocked && _needsOneTimeSetup) {
      return Scaffold(
        backgroundColor: const Color(0xFF090D1A),
        body: Container(
          width: double.infinity,
          height: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0A1128), Color(0xFF0D1B3E), Color(0xFF060913)],
            ),
          ),
          child: SafeArea(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _build3DLogo(size: 110),
                const SizedBox(height: 24),
                const Text(
                  'STREAMX PRIME',
                  style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 1.5),
                ),
                const SizedBox(height: 10),
                const Text(
                  'First-Time Smart Setup (One-Time Only)',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFFFFC400), fontSize: 17, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'All CloudStream, Stremio & Nuvio plugins are being saved permanently. This screen will never appear again.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 14, height: 1.4),
                ),
                const SizedBox(height: 32),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: LinearProgressIndicator(
                    value: _setupProgress > 0 ? _setupProgress : null,
                    minHeight: 12,
                    backgroundColor: Colors.white12,
                    color: const Color(0xFF00E5FF),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  _setupStep,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_unlocked) {
      return Stack(
        children: [
          widget.child,
          if (StreamXFirebaseService.instance.isAdmin)
            Positioned(
              left: 12,
              bottom: 76,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => setState(() => _showAdminDashboard = true),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFC400),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 8)],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.admin_panel_settings, color: Colors.black, size: 16),
                        SizedBox(width: 4),
                        Text('TARIQ ADMIN', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 11)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    }

    // Full-screen Nuvio-Style Login / Activation / Admin Screen
    return Scaffold(
      backgroundColor: const Color(0xFF090D1A),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0E1A3A), Color(0xFF090D1A)],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 10),
                Center(child: _build3DLogo(size: 96)),
                const SizedBox(height: 14),
                const Text(
                  'STREAMX PRIME',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 1.4),
                ),
                const SizedBox(height: 4),
                const Text(
                  '4K Movies • Dramas • All-Country Live TV • Watch Party',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFF00E5FF), fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 20),

                // Mode Switcher (Customer vs Separate Admin Login)
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _adminTab = false),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: !_adminTab ? const Color(0xFF00E5FF) : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'Customer Login',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: !_adminTab ? Colors.black : Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _adminTab = true),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: _adminTab ? const Color(0xFFFFC400) : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              'Admin Panel',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: _adminTab ? Colors.black : Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                if (!_adminTab) ...[
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.06),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _status == 'pending'
                              ? 'Activation Pending Approval'
                              : (_status == 'expired' ? 'Subscription Expired' : 'Enter Account Details'),
                          style: TextStyle(
                            color: _status == 'pending' ? const Color(0xFFFFC400) : Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Device ID: $_deviceId',
                          style: const TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _nameCtrl,
                          style: const TextStyle(color: Colors.white, fontSize: 16),
                          decoration: InputDecoration(
                            labelText: 'Your Full Name or Mobile Number',
                            labelStyle: const TextStyle(color: Colors.white70),
                            prefixIcon: const Icon(Icons.person, color: Color(0xFF00E5FF)),
                            filled: true,
                            fillColor: Colors.black38,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 52,
                          child: ElevatedButton(
                            onPressed: _busy ? null : _submitCustomerLogin,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF00E5FF),
                              foregroundColor: Colors.black,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            child: _busy
                                ? const CircularProgressIndicator(color: Colors.black)
                                : const Text('Continue / Refresh Status', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Subscription & Payment Info Card (Full Width, Clear Typography)
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: const Color(0xFF121D3D),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFFFC400).withOpacity(0.5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Subscription & Instant Activation',
                          style: TextStyle(color: Color(0xFFFFC400), fontSize: 17, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Account Title: TARIQ AHMAD
EasyPaisa / WhatsApp: 03296242076
Email: streamx.prime001@gmail.com',
                          style: TextStyle(color: Colors.white, fontSize: 15, height: 1.5),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  Clipboard.setData(const ClipboardData(text: '03296242076'));
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Copied: 03296242076')),
                                  );
                                },
                                icon: const Icon(Icons.copy, size: 18, color: Color(0xFFFFC400)),
                                label: const Text('Copy Number', style: TextStyle(color: Colors.white, fontSize: 13)),
                                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () {
                                  final msg = Uri.encodeComponent('Assalam-o-Alaikum Tariq bhai, please activate my StreamX Prime ID: $_deviceId (${_nameCtrl.text})');
                                  launchUrl(Uri.parse('https://wa.me/923296242076?text=$msg'), mode: LaunchMode.externalApplication);
                                },
                                icon: const Icon(Icons.chat, size: 18),
                                label: const Text('WhatsApp Admin', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF25D366),
                                  foregroundColor: Colors.black,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  // Separate Tariq Admin Login
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.06),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFFFC400).withOpacity(0.5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Tariq Admin Control Portal',
                          style: TextStyle(color: Color(0xFFFFC400), fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _adminNameCtrl,
                          style: const TextStyle(color: Colors.white, fontSize: 15),
                          decoration: InputDecoration(
                            labelText: 'Admin Name',
                            labelStyle: const TextStyle(color: Colors.white70),
                            prefixIcon: const Icon(Icons.badge, color: Color(0xFFFFC400)),
                            filled: true,
                            fillColor: Colors.black38,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _adminEmailCtrl,
                          style: const TextStyle(color: Colors.white, fontSize: 15),
                          decoration: InputDecoration(
                            labelText: 'Admin Email',
                            labelStyle: const TextStyle(color: Colors.white70),
                            prefixIcon: const Icon(Icons.email, color: Color(0xFFFFC400)),
                            filled: true,
                            fillColor: Colors.black38,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _adminPassCtrl,
                          obscureText: true,
                          style: const TextStyle(color: Colors.white, fontSize: 15),
                          decoration: InputDecoration(
                            labelText: 'Admin Password',
                            labelStyle: const TextStyle(color: Colors.white70),
                            prefixIcon: const Icon(Icons.lock, color: Color(0xFFFFC400)),
                            filled: true,
                            fillColor: Colors.black38,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 52,
                          child: ElevatedButton(
                            onPressed: _busy ? null : _submitAdminLogin,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFFFC400),
                              foregroundColor: Colors.black,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            child: _busy
                                ? const CircularProgressIndicator(color: Colors.black)
                                : const Text('Open Full Admin Dashboard', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class StreamXAdminDashboardScreen extends StatefulWidget {
  final VoidCallback onClose;
  const StreamXAdminDashboardScreen({super.key, required this.onClose});

  @override
  State<StreamXAdminDashboardScreen> createState() => _StreamXAdminDashboardScreenState();
}

class _StreamXAdminDashboardScreenState extends State<StreamXAdminDashboardScreen> {
  Map<String, Map<String, dynamic>> _users = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    await StreamXFirebaseService.instance.loadConfig();
    final u = await StreamXFirebaseService.instance.fetchAllUsers();
    if (!mounted) return;
    setState(() {
      _users = u;
      _loading = false;
    });
  }

  void _editUserPackage(String id, Map<String, dynamic> u) {
    final daysCtrl = TextEditingController(text: (u['packageDays'] ?? 30).toString());
    final priceCtrl = TextEditingController(text: (u['packagePrice'] ?? 500).toString());
    bool adult = u['adultEnabled'] == true;
    String status = (u['status'] ?? 'active').toString();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          backgroundColor: const Color(0xFF121D3D),
          title: Text('Manage: ${u['name'] ?? id}', style: const TextStyle(color: Colors.white)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: daysCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Package Days (e.g. 30, 90, 365)', labelStyle: TextStyle(color: Colors.white70)),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: priceCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Package Fee / Price (PKR)', labelStyle: TextStyle(color: Colors.white70)),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: ['active', 'pending', 'blocked'].contains(status) ? status : 'active',
                  dropdownColor: const Color(0xFF121D3D),
                  style: const TextStyle(color: Colors.white),
                  items: const [
                    DropdownMenuItem(value: 'active', child: Text('Active (Approved)')),
                    DropdownMenuItem(value: 'pending', child: Text('Pending')),
                    DropdownMenuItem(value: 'blocked', child: Text('Blocked')),
                  ],
                  onChanged: (v) => setSt(() => status = v ?? 'active'),
                ),
                SwitchListTile(
                  title: const Text('Allow 18+ VIP', style: TextStyle(color: Colors.white)),
                  value: adult,
                  onChanged: (v) => setSt(() => adult = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await StreamXFirebaseService.instance.deleteUser(id);
                if (ctx.mounted) Navigator.pop(ctx);
                _reload();
              },
              child: const Text('Delete User', style: TextStyle(color: Colors.redAccent)),
            ),
            ElevatedButton(
              onPressed: () async {
                await StreamXFirebaseService.instance.updateUserPackage(
                  id,
                  status: status,
                  days: int.tryParse(daysCtrl.text) ?? 30,
                  pricePkr: int.tryParse(priceCtrl.text) ?? 0,
                  adultEnabled: adult,
                );
                if (ctx.mounted) Navigator.pop(ctx);
                _reload();
              },
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00E5FF), foregroundColor: Colors.black),
              child: const Text('Save Package'),
            ),
          ],
        ),
      ),
    );
  }

  void _resetAdminCredentials() {
    final passCtrl = TextEditingController(text: StreamXFirebaseService.instance.adminPass);
    final pinCtrl = TextEditingController(text: StreamXFirebaseService.instance.adminPin);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF121D3D),
        title: const Text('Reset Admin Password & PIN', style: TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: passCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(labelText: 'New Admin Password', labelStyle: TextStyle(color: Colors.white70)),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: pinCtrl,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(labelText: 'New 18+ / Quick PIN', labelStyle: TextStyle(color: Colors.white70)),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              await StreamXFirebaseService.instance.updateAdminCredentials(
                newPass: passCtrl.text,
                newPin: pinCtrl.text,
              );
              if (ctx.mounted) Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Admin Credentials Updated!')));
            },
            child: const Text('Update'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fb = StreamXFirebaseService.instance;
    int totalRev = 0;
    int activeCnt = 0;
    for (final u in _users.values) {
      totalRev += int.tryParse((u['packagePrice'] ?? 0).toString()) ?? 0;
      if (u['status'] == 'active') activeCnt++;
    }

    return Scaffold(
      backgroundColor: const Color(0xFF090D1A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF121D3D),
        title: const Text('Tariq Admin Control Panel', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(onPressed: _resetAdminCredentials, icon: const Icon(Icons.key, color: Color(0xFFFFC400)), tooltip: 'Reset Password'),
          IconButton(onPressed: _reload, icon: const Icon(Icons.refresh, color: Colors.white)),
          TextButton(
            onPressed: widget.onClose,
            child: const Text('Open App', style: TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    _statCard('Total Users', '${_users.length}', const Color(0xFF00E5FF)),
                    const SizedBox(width: 8),
                    _statCard('Active', '$activeCnt', Colors.greenAccent),
                    const SizedBox(width: 8),
                    _statCard('Revenue', 'Rs.$totalRev', const Color(0xFFFFC400)),
                  ],
                ),
                const SizedBox(height: 14),
                Card(
                  color: const Color(0xFF121D3D),
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('Global 18+ VIP Section', style: TextStyle(color: Colors.white)),
                        value: fb.global18PlusEnabled,
                        onChanged: (v) async {
                          await fb.updateGlobalConfig({'global18Plus': v});
                          setState(() {});
                        },
                      ),
                      SwitchListTile(
                        title: const Text('All-Country Live TV Hub', style: TextStyle(color: Colors.white)),
                        value: fb.liveTvEnabled,
                        onChanged: (v) async {
                          await fb.updateGlobalConfig({'liveTv': v});
                          setState(() {});
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const Text('Customers & Packages (Tap to Set Days & PKR)', style: TextStyle(color: Color(0xFFFFC400), fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ..._users.entries.map((e) {
                  final u = e.value;
                  final st = (u['status'] ?? 'pending').toString();
                  final days = u['packageDays'] ?? 0;
                  final price = u['packagePrice'] ?? 0;
                  return Card(
                    color: Colors.white.withOpacity(0.06),
                    child: ListTile(
                      onTap: () => _editUserPackage(e.key, u),
                      title: Text('${u['name'] ?? 'User'} ($st)', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      subtitle: Text('ID: ${e.key}
Package: $days Days | Fee: Rs.$price', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      trailing: const Icon(Icons.edit, color: Color(0xFF00E5FF)),
                    ),
                  );
                }),
              ],
            ),
    );
  }

  Widget _statCard(String label, String val, Color col) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF121D3D),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: col.withOpacity(0.4)),
        ),
        child: Column(
          children: [
            Text(val, style: TextStyle(color: col, fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
