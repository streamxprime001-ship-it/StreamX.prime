import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'streamx_firebase_service.dart';

class StreamXAuthWrapper extends StatefulWidget {
  final Widget child;
  const StreamXAuthWrapper({super.key, required this.child});

  @override
  State<StreamXAuthWrapper> createState() => _StreamXAuthWrapperState();
}

class _StreamXAuthWrapperState extends State<StreamXAuthWrapper> {
  bool _checking = true;
  bool _unlocked = false;
  bool _isSignUp = false;
  bool _loading = false;
  String? _statusMsg;
  bool _showPayment = false;

  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _autoLogin();
  }

  Future<void> _autoLogin() async {
    final prefs = await SharedPreferences.getInstance();
    final e = prefs.getString('sx_email');
    final p = prefs.getString('sx_pass');
    if (e != null && p != null) {
      final res = await StreamXFirebaseService.instance.loginOrRegister(email: e, password: p);
      if (mounted) {
        setState(() {
          _checking = false;
          _unlocked = res['ok'] == true;
          _showPayment = res['pending'] == true;
          _statusMsg = res['msg']?.toString();
        });
      }
    } else {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _submit() async {
    if (_emailCtrl.text.trim().isEmpty || _passCtrl.text.trim().isEmpty) {
      setState(() => _statusMsg = 'Email aur Password likhein.');
      return;
    }
    setState(() {
      _loading = true;
      _statusMsg = null;
    });
    final res = await StreamXFirebaseService.instance.loginOrRegister(
      email: _emailCtrl.text,
      password: _passCtrl.text,
      name: _nameCtrl.text,
      isSignUp: _isSignUp,
    );
    if (mounted) {
      setState(() {
        _loading = false;
        _unlocked = res['ok'] == true;
        _showPayment = res['pending'] == true;
        _statusMsg = res['msg']?.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: Color(0xFF0A0E1A),
          body: Center(child: CircularProgressIndicator(color: Color(0xFF00D2FF))),
        ),
      );
    }
    if (_unlocked) {
      return Stack(
        textDirection: TextDirection.ltr,
        children: [
          widget.child,
          if (StreamXFirebaseService.instance.isAdmin)
            Positioned(
              right: 14,
              bottom: 86,
              child: Builder(
                builder: (ctx) => FloatingActionButton.small(
                  heroTag: 'sx_admin_btn',
                  backgroundColor: const Color(0xFFFFC300),
                  foregroundColor: Colors.black,
                  onPressed: () {
                    Navigator.of(ctx).push(MaterialPageRoute(builder: (_) => const StreamXAdminPanel()));
                  },
                  child: const Icon(Icons.admin_panel_settings),
                ),
              ),
            ),
        ],
      );
    }

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(scaffoldBackgroundColor: const Color(0xFF0A0E1A)),
      home: Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: const Color(0xFF121829),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFF00D2FF).withOpacity(0.4)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.play_circle_fill, size: 60, color: Color(0xFF00D2FF)),
                    const SizedBox(height: 10),
                    const Text('STREAMX PRIME', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, letterSpacing: 1.5)),
                    const SizedBox(height: 4),
                    const Text('VIP Movies, Dramas & Live Sports', style: TextStyle(color: Colors.white60, fontSize: 13)),
                    const SizedBox(height: 20),
                    if (_isSignUp) ...[
                      TextField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(labelText: 'Full Name', border: OutlineInputBorder()),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: _emailCtrl,
                      decoration: const InputDecoration(labelText: 'Email Address', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _passCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 16),
                    if (_statusMsg != null)
                      Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: Colors.amber.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(_statusMsg!, style: const TextStyle(color: Colors.amber, fontSize: 13), textAlign: TextAlign.center),
                      ),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00D2FF), foregroundColor: Colors.black),
                        onPressed: _loading ? null : _submit,
                        child: Text(_loading ? 'Please wait...' : (_isSignUp ? 'Create VIP Account' : 'Login to StreamX Prime'),
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _isSignUp = !_isSignUp;
                        _statusMsg = null;
                      }),
                      child: Text(_isSignUp ? 'Already have an account? Login' : 'New User? Create Account'),
                    ),
                    if (_showPayment || _isSignUp) ...[
                      const Divider(height: 24),
                      const Text('Subscription Activation (Easypaisa)', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFFFC300))),
                      const SizedBox(height: 6),
                      const Text('Account Title: TARIQ AHMAD\nEasypaisa: 03296242076\nSupport: streamxprime001@gmail.com',
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.5)),
                      const SizedBox(height: 8),
                      Builder(
                        builder: (ctx) => OutlinedButton.icon(
                          icon: const Icon(Icons.copy, size: 16),
                          label: const Text('Copy Easypaisa / WhatsApp Number'),
                          onPressed: () {
                            Clipboard.setData(const ClipboardData(text: '03296242076'));
                            ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('03296242076 Copied! Send screenshot on WhatsApp.')));
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StreamXAdminPanel extends StatefulWidget {
  const StreamXAdminPanel({super.key});

  @override
  State<StreamXAdminPanel> createState() => _StreamXAdminPanelState();
}

class _StreamXAdminPanelState extends State<StreamXAdminPanel> {
  final _svc = StreamXFirebaseService.instance;
  Map<String, Map<String, dynamic>> _users = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    await _svc.loadGlobalConfig();
    final u = await _svc.fetchAllUsers();
    if (mounted) {
      setState(() {
        _users = u;
        _loading = false;
      });
    }
  }

  Future<void> _setDaysDialog(String key, String name) async {
    final ctrl = TextEditingController(text: '30');
    final days = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Package Days: $name'),
        content: TextField(controller: ctrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Days (e.g. 7, 30, 90)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text) ?? 30), child: const Text('Activate')),
        ],
      ),
    );
    if (days != null) {
      final expiry = DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch;
      await _svc.updateUser(key, {'status': 'active', 'expiryMs': expiry});
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0E1A),
      appBar: AppBar(
        title: const Text('StreamX Prime Admin Panel'),
        backgroundColor: const Color(0xFF121829),
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _refresh)],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  color: const Color(0xFF121829),
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('Master 18+ Section (All Users)', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.redAccent)),
                        subtitle: const Text('Off karne par kisi ko 18+ section nazar nahi aayega'),
                        value: _svc.global18PlusEnabled,
                        onChanged: (v) async {
                          await _svc.updateGlobalConfig({'global18Plus': v});
                          setState(() {});
                        },
                      ),
                      SwitchListTile(
                        title: const Text('Live TV Feature'),
                        value: _svc.liveTvEnabled,
                        onChanged: (v) async {
                          await _svc.updateGlobalConfig({'liveTvEnabled': v});
                          setState(() {});
                        },
                      ),
                      SwitchListTile(
                        title: const Text('Downloads Feature'),
                        value: _svc.downloadsEnabled,
                        onChanged: (v) async {
                          await _svc.updateGlobalConfig({'downloadsEnabled': v});
                          setState(() {});
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text('Registered Users (${_users.length})', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                ..._users.entries.map((entry) {
                  final key = entry.key;
                  final u = entry.value;
                  final status = (u['status'] ?? 'pending').toString();
                  final allow18 = u['allow18Plus'] == true;
                  final exp = (u['expiryMs'] is int) ? u['expiryMs'] as int : int.tryParse('${u['expiryMs']}') ?? 0;
                  final remDays = exp > 0 ? ((exp - DateTime.now().millisecondsSinceEpoch) / 86400000).ceil() : 0;

                  return Card(
                    color: const Color(0xFF121829),
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(child: Text('${u['name']} (${u['email']})', style: const TextStyle(fontWeight: FontWeight.bold))),
                              Chip(
                                label: Text('$status • ${remDays > 0 ? "$remDays d" : "0 d"}', style: const TextStyle(fontSize: 11)),
                                backgroundColor: status == 'active' ? Colors.green.withOpacity(0.25) : Colors.orange.withOpacity(0.25),
                              ),
                            ],
                          ),
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('18+ Access (On / Off)', style: TextStyle(color: Colors.amber)),
                            value: allow18,
                            onChanged: (v) async {
                              await _svc.updateUser(key, {'allow18Plus': v});
                              _refresh();
                            },
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              ElevatedButton(
                                onPressed: () => _setDaysDialog(key, '${u['name']}'),
                                child: const Text('Set Days'),
                              ),
                              OutlinedButton(
                                onPressed: () async {
                                  await _svc.updateUser(key, {'deviceId': ''});
                                  _refresh();
                                },
                                child: const Text('Reset Device'),
                              ),
                              OutlinedButton(
                                onPressed: () async {
                                  await _svc.updateUser(key, {'status': status == 'blocked' ? 'active' : 'blocked'});
                                  _refresh();
                                },
                                child: Text(status == 'blocked' ? 'Unblock' : 'Block'),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete, color: Colors.redAccent),
                                onPressed: () async {
                                  await _svc.deleteUser(key);
                                  _refresh();
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
    );
  }
}
