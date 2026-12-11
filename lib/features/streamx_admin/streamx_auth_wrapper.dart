// ignore_for_file: deprecated_member_use, use_build_context_synchronously, unused_import
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/addons/data/addon_repository.dart';
import '../../core/cloudstream/cloudstream_repository.dart';
import '../../core/nuvio/data/nuvio_repository.dart';
import '../extensions/providers/extensions_controller.dart';
import '../home/presentation/home_provider.dart';
import 'streamx_firebase_service.dart';
import 'streamx_repos_config.dart';

class StreamXAuthWrapper extends ConsumerStatefulWidget {
  final Widget child;
  const StreamXAuthWrapper({super.key, required this.child});
  @override
  ConsumerState<StreamXAuthWrapper> createState() => _StreamXAuthWrapperState();
}

class _StreamXAuthWrapperState extends ConsumerState<StreamXAuthWrapper> {
  bool _checking = true, _unlocked = false, _setup = false, _adminTab = false, _showDash = false, _busy = false;
  String _status = 'login', _statusDetail = '', _deviceId = '', _step = 'Preparing StreamX Prime...';
  double _progress = 0.0;

  // Live App Update state
  bool _updateAvailable = false;
  bool _downloadingUpdate = false;
  double _updateProgress = 0.0;
  String _currentVersion = '1.0.0';

  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  final _aNameCtrl = TextEditingController(text: 'Tariq');
  final _aEmailCtrl = TextEditingController(text: 'streamx.prime001@gmail.com');
  final _aPassCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final prefs = await SharedPreferences.getInstance();
    _nameCtrl.text = prefs.getString('streamx_user_name') ?? '';
    _emailCtrl.text = prefs.getString('streamx_user_email') ?? '';
    _passCtrl.text = prefs.getString('streamx_user_pass') ?? '';

    final res = await StreamXFirebaseService.instance.registerOrCheckUser();
    final done = prefs.getBool('streamx_setup_v13_all_repos_done') ?? false;
    await _checkForAppUpdate();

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
        _statusDetail = '${res['message'] ?? ''}';
      });
    }
  }

  Future<void> _checkForAppUpdate() async {
    try {
      final info = await PackageInfo.fromPlatform();
      _currentVersion = info.version;
      final latest = StreamXFirebaseService.instance.latestAppVersion;
      final url = StreamXFirebaseService.instance.updateApkUrl;
      if (latest.isNotEmpty && url.startsWith('http') && latest != _currentVersion) {
        if (mounted) setState(() => _updateAvailable = true);
      }
    } catch (_) {}
  }

  Future<void> _downloadAndInstallUpdate() async {
    final url = StreamXFirebaseService.instance.updateApkUrl;
    if (!url.startsWith('http') || _downloadingUpdate) return;
    setState(() {
      _downloadingUpdate = true;
      _updateProgress = 0.05;
    });
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (mounted) {
        setState(() {
          _downloadingUpdate = false;
          _updateAvailable = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _downloadingUpdate = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Update download error: $e')),
        );
      }
    }
  }

        // A-to-Z All 4 Engines Auto-Installation (Live Master Index + Kids + 18+ VIP + Nuvio + Stremio)
  Future<void> _runSetup({bool force = false}) async {
    final prefs = await SharedPreferences.getInstance();
    if (!force && (prefs.getBool('streamx_setup_v13_all_repos_done') ?? false)) return;

    if (mounted) {
      setState(() {
        _setup = true;
        _progress = 0.05;
        _step = '1/4 Syncing SkyStream Providers...';
      });
    }

    // Engine 1: SkyStream
    try {
      final skyCtrl = ref.read(extensionsControllerProvider.notifier);
      await skyCtrl.ensureInitialized().timeout(const Duration(seconds: 15));
      for (final repoUrl in StreamXAtoZRepos.defaultSkyStreamRepos) {
        try {
          await skyCtrl.addRepository(repoUrl).timeout(const Duration(seconds: 25));
        } catch (_) {}
      }
      await Future.delayed(const Duration(seconds: 3));
      final st = ref.read(extensionsControllerProvider);
      final skyPlugins = st.availablePlugins.values.expand((e) => e).toList();
      if (skyPlugins.isNotEmpty) {
        await skyCtrl.installPlugins(skyPlugins).timeout(const Duration(seconds: 45));
      }
    } catch (_) {}

    // Engine 2: CloudStream (Curated + Live 40-Repo Master Index + Kids + 18+ VIP)
    if (mounted) {
      setState(() {
        _progress = 0.22;
        _step = '2/4 Fetching All CloudStream, Kids & 18+ Repositories...';
      });
    }
    try {
      final csCtrl = ref.read(cloudStreamRepositoryProvider.notifier);
      final csRepos = await StreamXAtoZRepos.getAllCloudStreamRepos(include18: true);
      final Set<String> repoUrls = {
        for (final r in csRepos) r['url']!,
      };

      // Also pull live repo URLs from official master repos-db.json
      try {
        final res = await Dio()
            .get<dynamic>(StreamXAtoZRepos.cloudStreamMasterIndex)
            .timeout(const Duration(seconds: 12));
        if (res.data is List) {
          for (final entry in (res.data as List)) {
            if (entry is Map && entry['url'] is String) {
              repoUrls.add(entry['url'] as String);
            }
          }
        }
      } catch (_) {}

      final urlList = repoUrls.toList();
      for (int i = 0; i < urlList.length; i += 6) {
        final batch = urlList.skip(i).take(6).toList();
        await Future.wait(batch.map((u) async {
          try {
            await csCtrl.addRepository(u).timeout(const Duration(seconds: 20));
          } catch (_) {}
        }));
      }

      for (int waitSec = 0; waitSec < 36; waitSec++) {
        await Future.delayed(const Duration(seconds: 1));
        final cur = ref.read(cloudStreamRepositoryProvider).repositories;
        final totalFound = cur.fold<int>(0, (sum, repo) => sum + repo.plugins.length);
        if (mounted) {
          setState(() {
            _step = '2/4 Loaded ${cur.length} repos ($totalFound plugins & 18+ VIP)...';
          });
        }
        if (cur.length >= urlList.length - 2 && waitSec >= 18) break;
      }

      final csState = ref.read(cloudStreamRepositoryProvider);
      final installedIds = csState.installed
          .map((e) => '${e.info.repositoryUrl}|${e.info.internalName}')
          .toSet();
      final allCsPlugins = csState.repositories
          .expand((repo) => repo.plugins)
          .where((p) => !installedIds.contains('${p.repositoryUrl}|${p.internalName}'))
          .toList();
      int doneCount = 0;
      for (int i = 0; i < allCsPlugins.length; i += 5) {
        final chunk = allCsPlugins.skip(i).take(5).toList();
        await Future.wait(chunk.map((plugin) async {
          try {
            await csCtrl.install(plugin, deferPublish: true).timeout(const Duration(seconds: 35));
          } catch (_) {
            try {
              await csCtrl.install(plugin, deferPublish: true).timeout(const Duration(seconds: 35));
            } catch (_) {}
          }
        }));
        doneCount += chunk.length;
        await Future.delayed(const Duration(milliseconds: 60));
        if (mounted && allCsPlugins.isNotEmpty) {
          setState(() {
            _progress = 0.25 + (0.45 * (doneCount / allCsPlugins.length));
            _step = '2/4 Installed $doneCount / ${allCsPlugins.length} CloudStream, Kids & 18+ plugins';
          });
        }
      }
    } catch (_) {}

      ref.read(cloudStreamRepositoryProvider.notifier).flushPublish();
    // Engine 3: Nuvio Scrapers
    if (mounted) {
      setState(() {
        _progress = 0.75;
        _step = '3/4 Syncing All Nuvio Scrapers...';
      });
    }
    try {
      await Future.delayed(const Duration(seconds: 2));
      final nuvioCtrl = ref.read(nuvioRepositoryProvider.notifier);
      for (final nUrl in StreamXAtoZRepos.defaultNuvioRepos) {
        try {
          final nRepo = await nuvioCtrl.addRepository(nUrl).timeout(const Duration(seconds: 25));
          await nuvioCtrl.prefetchCode(nRepo).timeout(const Duration(seconds: 25));
        } catch (_) {}
      }
    } catch (_) {}

    // Engine 4: Stremio Add-ons (Normal + Kids + 18+ VIP)
    if (mounted) {
      setState(() {
        _progress = 0.88;
        _step = '4/4 Installing Stremio, Kids & 18+ Add-ons...';
      });
    }
    try {
      final stremioCtrl = ref.read(addonRepositoryProvider.notifier);
      try {
        await stremioCtrl.autoUpdate().timeout(const Duration(seconds: 10));
      } catch (_) {}
      final allAddons = [
        ...StreamXAtoZRepos.defaultStremioAddons,
        ...StreamXAtoZRepos.adultStremioAddons,
      ];
      for (int i = 0; i < allAddons.length; i += 3) {
        final sBatch = allAddons.skip(i).take(3).toList();
        await Future.wait(sBatch.map((aUrl) async {
          try {
            await stremioCtrl.install(aUrl).timeout(const Duration(seconds: 45));
          } catch (_) {
            try {
              await stremioCtrl.install(aUrl).timeout(const Duration(seconds: 45));
            } catch (_) {}
          }
        }));
      }
    } catch (_) {}

    await prefs.setBool('streamx_setup_v13_all_repos_done', true);
    try {
      ref.invalidate(homeDataProvider);
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _progress = 1.0;
      _step = 'All 4 Engines, Kids, 18+ & Live TV Ready!';
      _setup = false;
    });
  }

  Future<void> _loginCustomer() async {
    if (_nameCtrl.text.trim().isEmpty || _emailCtrl.text.trim().isEmpty || _passCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter Username, Email, and Password')),
      );
      return;
    }
    setState(() => _busy = true);
    final res = await StreamXFirebaseService.instance.registerOrCheckUser(
      nameInput: _nameCtrl.text,
      emailInput: _emailCtrl.text,
      passInput: _passCtrl.text,
    );
    final prefs = await SharedPreferences.getInstance();
    final done = prefs.getBool('streamx_setup_v13_all_repos_done') ?? false;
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
    final ok = await StreamXFirebaseService.instance.loginAsAdmin(
      _aNameCtrl.text,
      _aEmailCtrl.text,
      _aPassCtrl.text,
    );
    final prefs = await SharedPreferences.getInstance();
    final done = prefs.getBool('streamx_setup_v13_all_repos_done') ?? false;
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid Admin Credentials')),
      );
    }
  }

  void _sendDetailsToWhatsApp() {
    final uname = _nameCtrl.text.trim();
    final uemail = _emailCtrl.text.trim();
    final upass = _passCtrl.text.trim();
    final msg = Uri.encodeComponent(
      'Assalam-o-Alaikum Tariq bhai! Please activate my StreamX Prime Account (Rs. 150 Package):\n'
      '• Username: $uname\n'
      '• Email: $uemail\n'
      '• Password: $upass\n'
      '• Device ID: $_deviceId\n'
      '(Attaching Rs. 150 payment screenshot below)',
    );
    launchUrl(
      Uri.parse('https://wa.me/${StreamXFirebaseService.supportWhatsApp}?text=$msg'),
      mode: LaunchMode.externalApplication,
    );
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
              child: const Icon(Icons.play_circle_fill_rounded, color: Color(0xFFFFFC00), size: 54),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(
        backgroundColor: Color(0xFF000000),
        body: Center(child: CircularProgressIndicator(color: Color(0xFF00E5FF))),
      );
    }
    if (_showDash) {
      return StreamXAdminDashboardScreen(
        onClose: () => setState(() => _showDash = false),
        onForceSyncAll: () {
          setState(() => _showDash = false);
          _runSetup(force: true);
        },
      );
    }
    if (_unlocked && _setup) {
      return Scaffold(
        backgroundColor: const Color(0xFF000000),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _logo(105),
                const SizedBox(height: 20),
                const Text(
                  'STREAMX PRIME',
                  style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 1.4),
                ),
                const SizedBox(height: 10),
                const Text(
                  'A-to-Z 4-Engine Auto Setup (One-Time Only)',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFFFFFC00), fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'SkyStream • CloudStream • Nuvio • Stremio plugins are being saved permanently (Zero Reset).',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 26),
                LinearProgressIndicator(
                  value: _progress > 0 ? _progress : null,
                  minHeight: 12,
                  backgroundColor: Colors.white12,
                  color: const Color(0xFF00E5FF),
                ),
                const SizedBox(height: 14),
                Text(
                  _step,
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
          // In-App Live Update Banner (Appears when Tariq pushes a new version)
          if (_updateAvailable)
            Positioned(
              top: MediaQuery.of(context).padding.top + 8,
              left: 12,
              right: 12,
              child: Material(
                color: Colors.transparent,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFFFFC00), width: 1.5),
                    boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 12)],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.system_update_rounded, color: Color(0xFFFFFC00), size: 24),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'New Update v${StreamXFirebaseService.instance.latestAppVersion} Available!',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                                ),
                                if (StreamXFirebaseService.instance.updateNotes.isNotEmpty)
                                  Text(
                                    StreamXFirebaseService.instance.updateNotes,
                                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                                  ),
                              ],
                            ),
                          ),
                          if (!_downloadingUpdate)
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFFFFC00),
                                foregroundColor: Colors.black,
                              ),
                              onPressed: _downloadAndInstallUpdate,
                              child: const Text('Update Now', style: TextStyle(fontWeight: FontWeight.w900)),
                            ),
                        ],
                      ),
                      if (_downloadingUpdate) ...[
                        const SizedBox(height: 8),
                        LinearProgressIndicator(value: _updateProgress, color: const Color(0xFF00E5FF)),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          // Floating TARIQ ADMIN Button (Only visible to Tariq)
          if (StreamXFirebaseService.instance.isAdmin)
            Positioned(
              left: 12,
              bottom: 76,
              child: GestureDetector(
                onTap: () => setState(() => _showDash = true),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFC00),
                    borderRadius: BorderRadius.circular(20),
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
        ],
      );
    }

    // Pure Black & White Login / Registration + Rs. 150 Payment Screen
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: _logo(92)),
              const SizedBox(height: 12),
              const Text(
                'STREAMX PRIME',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 1.4),
              ),
              const SizedBox(height: 4),
              const Text(
                '4K Movies • Dramas • All-Country Live TV • Zero Reset',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => setState(() => _adminTab = false),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: !_adminTab ? Colors.white : Colors.white12,
                        foregroundColor: !_adminTab ? Colors.black : Colors.white,
                      ),
                      child: const Text('Customer Account', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => setState(() => _adminTab = true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _adminTab ? const Color(0xFFFFFC00) : Colors.white12,
                        foregroundColor: _adminTab ? Colors.black : Colors.white,
                      ),
                      child: const Text('Admin Panel', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (!_adminTab) ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0E0E0E),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _status == 'pending'
                            ? 'Account Created • Waiting Admin Activation'
                            : (_status == 'expired'
                                ? 'Package Expired • Renew Rs. 150'
                                : (_status == 'blocked' ? 'Account Blocked by Admin' : 'Create One-Device Account')),
                        style: const TextStyle(color: Color(0xFFFFFC00), fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text('Locked Device ID: $_deviceId', style: const TextStyle(color: Colors.white60, fontSize: 12)),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _nameCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'Username',
                          labelStyle: TextStyle(color: Colors.white70),
                          prefixIcon: Icon(Icons.person, color: Colors.white),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'Email Address',
                          labelStyle: TextStyle(color: Colors.white70),
                          prefixIcon: Icon(Icons.email, color: Colors.white),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _passCtrl,
                        obscureText: true,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'Password',
                          labelStyle: TextStyle(color: Colors.white70),
                          prefixIcon: Icon(Icons.lock, color: Colors.white),
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 48,
                        child: ElevatedButton(
                          onPressed: _busy ? null : _loginCustomer,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black,
                          ),
                          child: _busy
                              ? const CircularProgressIndicator(color: Colors.black)
                              : Text(
                                  _status == 'login' ? 'Create Account / Submit' : 'Refresh Activation Status',
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                // Payment & WhatsApp Screenshot Card (Rs. 150 Fee)
                if (_status == 'device_locked' || _status == 'non-active' || _status == 'invalid_credentials') ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2A1014),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.redAccent, width: 1.3),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _status == 'device_locked'
                            ? 'Device Authorization Required'
                            : (_status == 'non-active'
                                ? 'Account Deactivated (NON-ACTIVE)'
                                : 'Login Failed'),
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _statusDetail.isNotEmpty
                            ? _statusDetail
                            : (_status == 'device_locked'
                                ? 'This account is registered on another phone. Ask Admin to press RESET DEVICE, then tap Refresh.'
                                : 'Your account is currently NON-ACTIVE. Contact Admin for activation.'),
                        style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.4),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () => setState(() => _status = 'login'),
                        icon: const Icon(Icons.switch_account, size: 18, color: Colors.white),
                        label: const Text(
                          'Re-Enter Email / Switch Account',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF111111),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFFFFC00), width: 1.3),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Monthly Subscription Fee: Rs. 150',
                        style: TextStyle(color: Color(0xFFFFFC00), fontSize: 18, fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Account Title: TARIQ AHMAD\nEasyPaisa: 03296242076\n\nSend Rs. 150 fee and tap WhatsApp below to send your Username, Email, Password & Payment Screenshot for instant activation:',
                        style: TextStyle(color: Colors.white, fontSize: 14, height: 1.45),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Clipboard.setData(const ClipboardData(text: StreamXFirebaseService.easyPaisaNumber));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Copied: 03296242076')),
                                );
                              },
                              icon: const Icon(Icons.copy, size: 17, color: Color(0xFFFFFC00)),
                              label: const Text('Copy 03296242076', style: TextStyle(color: Colors.white, fontSize: 12)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: _sendDetailsToWhatsApp,
                              icon: const Icon(Icons.chat, size: 18),
                              label: const Text('WhatsApp + Screenshot', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF25D366),
                                foregroundColor: Colors.black,
                              ),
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
                  decoration: BoxDecoration(
                    color: const Color(0xFF0E0E0E),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white24),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Tariq Admin Control Portal',
                        style: TextStyle(color: Color(0xFFFFFC00), fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _aNameCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(labelText: 'Admin Name', labelStyle: TextStyle(color: Colors.white70)),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _aEmailCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(labelText: 'Admin Email', labelStyle: TextStyle(color: Colors.white70)),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _aPassCtrl,
                        obscureText: true,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(labelText: 'Admin Password', labelStyle: TextStyle(color: Colors.white70)),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 48,
                        child: ElevatedButton(
                          onPressed: _busy ? null : _loginAdmin,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFFFFC00),
                            foregroundColor: Colors.black,
                          ),
                          child: _busy
                              ? const CircularProgressIndicator(color: Colors.black)
                              : const Text('Open Full Admin Dashboard', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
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
  final VoidCallback onForceSyncAll;
  const StreamXAdminDashboardScreen({
    super.key,
    required this.onClose,
    required this.onForceSyncAll,
  });
  @override
  State<StreamXAdminDashboardScreen> createState() => _StreamXAdminDashboardScreenState();
}

class _StreamXAdminDashboardScreenState extends State<StreamXAdminDashboardScreen> {
  UsersMap _users = {};
  bool _loading = true, _showReset = false, _showUpdatePush = false, _editAdult = true;
  String? _editId;
  String _editStatus = 'active';
  final _daysCtrl = TextEditingController(text: '30');
  final _priceCtrl = TextEditingController(text: '150');
  final _passCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();

  final _updVerCtrl = TextEditingController();
  final _updUrlCtrl = TextEditingController();
  final _updNotesCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    await StreamXFirebaseService.instance.loadConfig();
    _updVerCtrl.text = StreamXFirebaseService.instance.latestAppVersion;
    _updUrlCtrl.text = StreamXFirebaseService.instance.updateApkUrl;
    _updNotesCtrl.text = StreamXFirebaseService.instance.updateNotes;
    final u = await StreamXFirebaseService.instance.fetchAllUsers();
    if (!mounted) return;
    setState(() {
      _users = u;
      _loading = false;
    });
  }

  void _openEdit(String id, JsonMap u) {
    _daysCtrl.text = '${u['packageDays'] ?? 30}';
    _priceCtrl.text = '${u['packagePrice'] ?? 150}';
    _editAdult = u['adultEnabled'] != false;
    final st = '${u['status'] ?? 'active'}';
    _editStatus = ['active', 'pending', 'blocked'].contains(st) ? st : 'active';
    setState(() {
      _editId = id;
      _showReset = false;
      _showUpdatePush = false;
    });
  }

  void _openReset() {
    _passCtrl.text = StreamXFirebaseService.instance.adminPass;
    _pinCtrl.text = StreamXFirebaseService.instance.adminPin;
    setState(() {
      _showReset = true;
      _editId = null;
      _showUpdatePush = false;
    });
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
      backgroundColor: const Color(0xFF000000),
      appBar: AppBar(
        backgroundColor: const Color(0xFF111111),
        title: const Text('Tariq Admin Panel', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            tooltip: 'Push App Update',
            onPressed: () => setState(() {
              _showUpdatePush = true;
              _editId = null;
              _showReset = false;
            }),
            icon: const Icon(Icons.system_update_alt, color: Color(0xFF00E5FF)),
          ),
          IconButton(onPressed: _openReset, icon: const Icon(Icons.key, color: Color(0xFFFFFC00))),
          IconButton(onPressed: _reload, icon: const Icon(Icons.refresh, color: Colors.white)),
          TextButton(
            onPressed: widget.onClose,
            child: const Text('Open App', style: TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: Stack(
        children: [
          _loading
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
                        _card('Revenue', 'Rs.$rev', const Color(0xFFFFFC00)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF00E5FF),
                        foregroundColor: Colors.black,
                      ),
                      onPressed: widget.onForceSyncAll,
                      icon: const Icon(Icons.sync),
                      label: const Text('Re-Sync All 4 Engines (A-to-Z Plugins)', style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      title: const Text('Global 18+ VIP Access', style: TextStyle(color: Colors.white)),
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
                    const Text(
                      'Customers (Tap to Activate 30 Days / Block / Delete)',
                      style: TextStyle(color: Color(0xFFFFFC00), fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    ..._users.entries.map((e) {
                      final u = e.value;
                      return Card(
                        color: const Color(0xFF141414),
                        child: ListTile(
                          onTap: () => _openEdit(e.key, u),
                          title: Text(
                            '${u['name'] ?? 'User'} (${u['status'] ?? 'pending'})',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            'Email: ${u['email'] ?? '-'} | Pass: ${u['password'] ?? '-'}\nID: ${e.key} | ${u['packageDays'] ?? 30} Days | Rs.${u['packagePrice'] ?? 150}',
                            style: const TextStyle(color: Colors.white70, fontSize: 11),
                          ),
                          trailing: const Icon(Icons.edit, color: Color(0xFF00E5FF)),
                        ),
                      );
                    }),
                  ],
                ),
          if (_editId != null)
            Container(
              color: Colors.black87,
              alignment: Alignment.center,
              padding: const EdgeInsets.all(18),
              child: Card(
                color: const Color(0xFF141414),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Manage: ${_users[_editId]?['name'] ?? _editId}',
                        style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _daysCtrl,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(labelText: 'Package Days (30, 90, 365)'),
                      ),
                      TextField(
                        controller: _priceCtrl,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(labelText: 'Package Fee (PKR)'),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          for (final stOpt in [
                            ('active', 'Active', Colors.greenAccent),
                            ('pending', 'Pending', Colors.amberAccent),
                            ('blocked', 'Blocked', Colors.redAccent),
                          ])
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 3),
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: _editStatus == stOpt.$1
                                        ? stOpt.$3.withValues(alpha: 0.22)
                                        : Colors.transparent,
                                    side: BorderSide(
                                      color: _editStatus == stOpt.$1 ? stOpt.$3 : Colors.white24,
                                      width: _editStatus == stOpt.$1 ? 1.6 : 1,
                                    ),
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                  ),
                                  onPressed: () => setState(() => _editStatus = stOpt.$1),
                                  child: Text(
                                    stOpt.$2,
                                    style: TextStyle(
                                      color: _editStatus == stOpt.$1 ? stOpt.$3 : Colors.white70,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFF00E5FF)),
                            foregroundColor: const Color(0xFF00E5FF),
                          ),
                          onPressed: () async {
                            final id = _editId!;
                            await fb.resetUserDevice(id);
                            await _reload();
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Device ID Reset! User can now login on new phone.'),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.phonelink_erase, size: 18),
                          label: const Text(
                            'Reset Device ID (Allow New Phone)',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      SwitchListTile(
                        title: const Text('Allow 18+ VIP', style: TextStyle(color: Colors.white)),
                        value: _editAdult,
                        onChanged: (v) => setState(() => _editAdult = v),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => setState(() => _editId = null),
                            child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
                          ),
                          TextButton(
                            onPressed: () async {
                              final id = _editId!;
                              setState(() => _editId = null);
                              await fb.deleteUser(id);
                              _reload();
                            },
                            child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
                          ),
                          ElevatedButton(
                            onPressed: () async {
                              final id = _editId!;
                              setState(() => _editId = null);
                              await fb.updateUserPackage(
                                id,
                                status: _editStatus,
                                days: int.tryParse(_daysCtrl.text) ?? 30,
                                pricePkr: int.tryParse(_priceCtrl.text) ?? 150,
                                adultEnabled: _editAdult,
                              );
                              _reload();
                            },
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_showReset)
            Container(
              color: Colors.black87,
              alignment: Alignment.center,
              padding: const EdgeInsets.all(18),
              child: Card(
                color: const Color(0xFF141414),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Reset Admin Password & PIN',
                        style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                      TextField(
                        controller: _passCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(labelText: 'New Admin Password'),
                      ),
                      TextField(
                        controller: _pinCtrl,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(labelText: 'New PIN'),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => setState(() => _showReset = false),
                            child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
                          ),
                          ElevatedButton(
                            onPressed: () async {
                              setState(() => _showReset = false);
                              await fb.updateAdminCredentials(newPass: _passCtrl.text, newPin: _pinCtrl.text);
                            },
                            child: const Text('Update'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_showUpdatePush)
            Container(
              color: Colors.black87,
              alignment: Alignment.center,
              padding: const EdgeInsets.all(18),
              child: Card(
                color: const Color(0xFF141414),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Push Live App Update to Customers',
                        style: TextStyle(color: Color(0xFF00E5FF), fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                      TextField(
                        controller: _updVerCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(labelText: 'New Version (e.g. 1.0.2)'),
                      ),
                      TextField(
                        controller: _updUrlCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(labelText: 'Direct APK Download Link (https://...)'),
                      ),
                      TextField(
                        controller: _updNotesCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(labelText: 'Update Notes'),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => setState(() => _showUpdatePush = false),
                            child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
                          ),
                          ElevatedButton(
                            onPressed: () async {
                              setState(() => _showUpdatePush = false);
                              await fb.pushAppUpdate(
                                version: _updVerCtrl.text,
                                apkUrl: _updUrlCtrl.text,
                                notes: _updNotesCtrl.text,
                              );
                            },
                            child: const Text('Push Update'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _card(String l, String v, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFF141414), borderRadius: BorderRadius.circular(12)),
          child: Column(
            children: [
              Text(v, style: TextStyle(color: c, fontSize: 17, fontWeight: FontWeight.w900)),
              Text(l, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ],
          ),
        ),
      );
}
