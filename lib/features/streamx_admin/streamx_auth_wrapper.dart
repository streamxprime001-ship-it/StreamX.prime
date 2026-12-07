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
  bool _checking = true, _unlocked = false, _setup = false, _adminTab = false, _showDash = false, _busy = false;
  String _status = 'login', _deviceId = '', _step = 'Preparing StreamX Prime Engine...';
  double _progress = 0.0;

  final _nameCtrl = TextEditingController();
  final _aNameCtrl = TextEditingController(text: 'Tariq');
  final _aEmailCtrl = TextEditingController(text: 'streamx.prime001@gmail.com');
  final _aPassCtrl = TextEditingController();

  static const List<String> _repos = [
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
    _init();
  }

  Future<void> _init() async {
    final prefs = await SharedPreferences.getInstance();
    _nameCtrl.text = prefs.getString('streamx_user_name') ?? '';
    final res = await StreamXFirebaseService.instance.registerOrCheckUser();
    final done = prefs.getBool('streamx_setup_v2_done') ?? false;
    if (!mounted) return;
    if (res['allowed'] == true) {
      setState(() {
        _unlocked = true;
        _checking = false;
        _deviceId = '${res['deviceId'] ?? ''}';
        _setup = !done;
      });
      if (!done) _runSetup();
    } else {
      setState(() {
        _unlocked = false;
        _checking = false;
        _deviceId = '${res['deviceId'] ?? ''}';
        _status = res['needsLogin'] == true ? 'login' : '${res['status'] ?? 'pending'}';
      });
    }
  }

  Future<void> _runSetup() async {
    final prefs = await SharedPreferences.getInstance();
    final ctrl = ref.read(extensionsControllerProvider.notifier);
    for (int i = 0; i < _repos.length; i++) {
      if (!mounted) return;
      setState(() {
        _progress = (i + 1) / (_repos.length + 2);
        _step = 'Syncing CloudStream, Stremio & Nuvio (${i + 1}/${_repos.length})...';
      });
      try {
        await ctrl.addRepository(_repos[i]).timeout(const Duration(seconds: 8));
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        _progress = 0.88;
        _step = 'Saving All A-to-Z Plugins Permanently...';
      });
    }
    try {
      final st = ref.read(extensionsControllerProvider);
      final list = st.availablePlugins.values.expand((e) => e).take(40).toList();
      if (list.isNotEmpty) {
        await ctrl.installPlugins(list, quiet: true).timeout(const Duration(seconds: 15));
      }
    } catch (_) {}
    await prefs.setBool('streamx_setup_v2_done', true);
    if (!mounted) return;
    setState(() {
      _progress = 1.0;
      _setup = false;
    });
  }

  Future<void> _loginCustomer() async {
    if (_nameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter Name or Mobile Number')));
      return;
    }
    setState(() => _busy = true);
    final res = await StreamXFirebaseService.instance.registerOrCheckUser(nameInput: _nameCtrl.text);
    final prefs = await SharedPreferences.getInstance();
    final done = prefs.getBool('streamx_setup_v2_done') ?? false;
    if (!mounted) return;
    setState(() {
      _busy = false;
      _deviceId = '${res['deviceId'] ?? _deviceId}';
      if (res['allowed'] == true) {
        _unlocked = true;
        _setup = !done;
        if (!done) _runSetup();
      } else {
        _status = '${res['status'] ?? 'pending'}';
      }
    });
  }

  Future<void> _loginAdmin() async {
    setState(() => _busy = true);
    final ok = await StreamXFirebaseService.instance.loginAsAdmin(_aNameCtrl.text, _aEmailCtrl.text, _aPassCtrl.text);
    final prefs = await SharedPreferences.getInstance();
    final done = prefs.getBool('streamx_setup_v2_done') ?? false;
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      setState(() {
        _unlocked = true;
        _showDash = true;
        _setup = !done;
      });
      if (!done) _runSetup();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Invalid Admin Email or Password')));
    }
  }

  Widget _logo(double s) => Container(
        width: s,
        height: s,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [BoxShadow(color: Color(0x8800E5FF), blurRadius: 24)],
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
  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(backgroundColor: Color(0xFF090D1A), body: Center(child: CircularProgressIndicator(color: Color(0xFF00E5FF))));
    }
    if (_showDash) {
      return StreamXAdminDashboardScreen(onClose: () => setState(() => _showDash = false));
    }
    if (_unlocked && _setup) {
      return Scaffold(
        backgroundColor: const Color(0xFF090D1A),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _logo(110),
                const SizedBox(height: 22),
                const Text('STREAMX PRIME', style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 1.4)),
                const SizedBox(height: 10),
                const Text('First-Time Smart Setup (One-Time Only)', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFFFC400), fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text('CloudStream, Stremio & Nuvio plugins are being saved permanently.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 14)),
                const SizedBox(height: 28),
                LinearProgressIndicator(value: _progress > 0 ? _progress : null, minHeight: 12, backgroundColor: Colors.white12, color: const Color(0xFF00E5FF)),
                const SizedBox(height: 14),
                Text(_step, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 14, fontWeight: FontWeight.w600)),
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
              child: GestureDetector(
                onTap: () => setState(() => _showDash = true),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(color: const Color(0xFFFFC400), borderRadius: BorderRadius.circular(20)),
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
        ],
      );
    }
    return Scaffold(
      backgroundColor: const Color(0xFF090D1A),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: _logo(92)),
              const SizedBox(height: 12),
              const Text('STREAMX PRIME', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 1.4)),
              const SizedBox(height: 4),
              const Text('4K Movies • Dramas • All-Country Live TV • Watch Party', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF00E5FF), fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => setState(() => _adminTab = false),
                      style: ElevatedButton.styleFrom(backgroundColor: !_adminTab ? const Color(0xFF00E5FF) : Colors.white10, foregroundColor: !_adminTab ? Colors.black : Colors.white),
                      child: const Text('Customer Login', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => setState(() => _adminTab = true),
                      style: ElevatedButton.styleFrom(backgroundColor: _adminTab ? const Color(0xFFFFC400) : Colors.white10, foregroundColor: _adminTab ? Colors.black : Colors.white),
                      child: const Text('Admin Panel', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (!_adminTab) ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.06), borderRadius: BorderRadius.circular(16)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(_status == 'pending' ? 'Activation Pending Approval' : (_status == 'expired' ? 'Subscription Expired' : 'Enter Account Details'), style: const TextStyle(color: Color(0xFFFFC400), fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      Text('Device ID: $_deviceId', style: const TextStyle(color: Colors.white60, fontSize: 12)),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _nameCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(labelText: 'Your Name or Mobile Number', labelStyle: TextStyle(color: Colors.white70), prefixIcon: Icon(Icons.person, color: Color(0xFF00E5FF))),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 50,
                        child: ElevatedButton(
                          onPressed: _busy ? null : _loginCustomer,
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00E5FF), foregroundColor: Colors.black),
                          child: _busy ? const CircularProgressIndicator(color: Colors.black) : const Text('Continue / Refresh Status', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: const Color(0xFF121D3D), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFFFC400).withOpacity(0.5))),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('Subscription & Instant Activation', style: TextStyle(color: Color(0xFFFFC400), fontSize: 17, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      const Text('Account Title: TARIQ AHMAD
EasyPaisa / WhatsApp: 03296242076
Email: streamx.prime001@gmail.com', style: TextStyle(color: Colors.white, fontSize: 15, height: 1.5)),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Clipboard.setData(const ClipboardData(text: '03296242076'));
                                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied: 03296242076')));
                              },
                              icon: const Icon(Icons.copy, size: 18, color: Color(0xFFFFC400)),
                              label: const Text('Copy Number', style: TextStyle(color: Colors.white)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: () {
                                final msg = Uri.encodeComponent('Assalam-o-Alaikum Tariq bhai, activate StreamX Prime ID: $_deviceId (${_nameCtrl.text})');
                                launchUrl(Uri.parse('https://wa.me/923296242076?text=$msg'), mode: LaunchMode.externalApplication);
                              },
                              icon: const Icon(Icons.chat, size: 18),
                              label: const Text('WhatsApp Admin', style: TextStyle(fontWeight: FontWeight.bold)),
                              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366), foregroundColor: Colors.black),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.06), borderRadius: BorderRadius.circular(16)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('Tariq Admin Control Portal', style: TextStyle(color: Color(0xFFFFC400), fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 12),
                      TextField(controller: _aNameCtrl, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: 'Admin Name', labelStyle: TextStyle(color: Colors.white70))),
                      const SizedBox(height: 10),
                      TextField(controller: _aEmailCtrl, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: 'Admin Email', labelStyle: TextStyle(color: Colors.white70))),
                      const SizedBox(height: 10),
                      TextField(controller: _aPassCtrl, obscureText: true, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: 'Admin Password', labelStyle: TextStyle(color: Colors.white70))),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 50,
                        child: ElevatedButton(
                          onPressed: _busy ? null : _loginAdmin,
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFFC400), foregroundColor: Colors.black),
                          child: _busy ? const CircularProgressIndicator(color: Colors.black) : const Text('Open Full Admin Dashboard', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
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
  UsersMap _users = {};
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

  void _editUser(String id, JsonMap u) {
    final daysCtrl = TextEditingController(text: '${u['packageDays'] ?? 30}');
    final priceCtrl = TextEditingController(text: '${u['packagePrice'] ?? 500}');
    bool adult = u['adultEnabled'] == true;
    String st = '${u['status'] ?? 'active'}';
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
                TextField(controller: daysCtrl, keyboardType: TextInputType.number, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: 'Package Days (30, 90, 365)')),
                TextField(controller: priceCtrl, keyboardType: TextInputType.number, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: 'Package Fee (PKR)')),
                DropdownButtonFormField<String>(
                  value: ['active', 'pending', 'blocked'].contains(st) ? st : 'active',
                  dropdownColor: const Color(0xFF121D3D),
                  style: const TextStyle(color: Colors.white),
                  items: const [
                    DropdownMenuItem(value: 'active', child: Text('Active')),
                    DropdownMenuItem(value: 'pending', child: Text('Pending')),
                    DropdownMenuItem(value: 'blocked', child: Text('Blocked')),
                  ],
                  onChanged: (v) => setSt(() => st = v ?? 'active'),
                ),
                SwitchListTile(title: const Text('Allow 18+ VIP', style: TextStyle(color: Colors.white)), value: adult, onChanged: (v) => setSt(() => adult = v)),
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
              child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
            ),
            ElevatedButton(
              onPressed: () async {
                await StreamXFirebaseService.instance.updateUserPackage(id, status: st, days: int.tryParse(daysCtrl.text) ?? 30, pricePkr: int.tryParse(priceCtrl.text) ?? 0, adultEnabled: adult);
                if (ctx.mounted) Navigator.pop(ctx);
                _reload();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _resetPass() {
    final pCtrl = TextEditingController(text: StreamXFirebaseService.instance.adminPass);
    final pinCtrl = TextEditingController(text: StreamXFirebaseService.instance.adminPin);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF121D3D),
        title: const Text('Reset Admin Password & PIN', style: TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: pCtrl, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: 'New Password')),
            TextField(controller: pinCtrl, keyboardType: TextInputType.number, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: 'New VIP PIN')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              await StreamXFirebaseService.instance.updateAdminCredentials(newPass: pCtrl.text, newPin: pinCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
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
    int rev = 0, act = 0;
    for (final u in _users.values) {
      rev += int.tryParse('${u['packagePrice'] ?? 0}') ?? 0;
      if (u['status'] == 'active') act++;
    }
    return Scaffold(
      backgroundColor: const Color(0xFF090D1A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF121D3D),
        title: const Text('Tariq Admin Panel', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(onPressed: _resetPass, icon: const Icon(Icons.key, color: Color(0xFFFFC400))),
          IconButton(onPressed: _reload, icon: const Icon(Icons.refresh, color: Colors.white)),
          TextButton(onPressed: widget.onClose, child: const Text('Open App', style: TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.bold))),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                Row(
                  children: [
                    _card('Users', '${_users.length}', const Color(0xFF00E5FF)),
                    const SizedBox(width: 8),
                    _card('Active', '$act', Colors.greenAccent),
                    const SizedBox(width: 8),
                    _card('Revenue', 'Rs.$rev', const Color(0xFFFFC400)),
                  ],
                ),
                const SizedBox(height: 12),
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
                const SizedBox(height: 10),
                const Text('Customers (Tap to Set Days & PKR)', style: TextStyle(color: Color(0xFFFFC400), fontWeight: FontWeight.bold)),
                ..._users.entries.map((e) {
                  final u = e.value;
                  return Card(
                    color: Colors.white.withOpacity(0.06),
                    child: ListTile(
                      onTap: () => _editUser(e.key, u),
                      title: Text('${u['name'] ?? 'User'} (${u['status'] ?? 'pending'})', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      subtitle: Text('ID: ${e.key}
${u['packageDays'] ?? 0} Days | Rs.${u['packagePrice'] ?? 0}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      trailing: const Icon(Icons.edit, color: Color(0xFF00E5FF)),
                    ),
                  );
                }),
              ],
            ),
    );
  }

  Widget _card(String l, String v, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFF121D3D), borderRadius: BorderRadius.circular(12)),
          child: Column(
            children: [
              Text(v, style: TextStyle(color: c, fontSize: 17, fontWeight: FontWeight.w900)),
              Text(l, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ],
          ),
        ),
      );
}
