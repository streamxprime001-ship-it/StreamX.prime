// ignore_for_file: deprecated_member_use, use_build_context_synchronously, unused_import
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'streamx_setup_manager.dart';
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
  static const MethodChannel _installerChannel =
      MethodChannel('dev.akash.skystream/app_installer');
  bool _updateAvailable = false;
  String _updateStatusText = '';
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
    final done = prefs.getBool('streamx_setup_v14_verified_done') ?? false;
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

  String _normalizeApkDownloadUrl(String raw) {
    final u = raw.trim();
    final m1 = RegExp(r'drive\.google\.com/file/d/([a-zA-Z0-9_-]+)').firstMatch(u);
    if (m1 != null) {
      return 'https://drive.google.com/uc?export=download&id=${m1.group(1)}';
    }
    final m2 = RegExp(r'drive\.google\.com/open\?id=([a-zA-Z0-9_-]+)').firstMatch(u);
    if (m2 != null) {
      return 'https://drive.google.com/uc?export=download&id=${m2.group(1)}';
    }
    return u;
  }

  Future<void> _downloadAndInstallUpdate() async {
    final rawUrl = StreamXFirebaseService.instance.updateApkUrl;
    if (!rawUrl.startsWith('http') || _downloadingUpdate) return;
    final url = _normalizeApkDownloadUrl(rawUrl);

    setState(() {
      _downloadingUpdate = true;
      _updateProgress = 0.02;
      _updateStatusText = 'Downloading update APK...';
    });

    try {
      final dir = await getTemporaryDirectory();
      final apkPath = '${dir.path}/streamx_prime_update.apk';
      final apkFile = File(apkPath);
      if (await apkFile.exists()) {
        await apkFile.delete();
      }

      await Dio().download(
        url,
        apkPath,
        options: Options(
          followRedirects: true,
          maxRedirects: 8,
          receiveTimeout: const Duration(minutes: 6),
        ),
        onReceiveProgress: (received, total) {
          if (!mounted) return;
          if (total > 0) {
            setState(() {
              _updateProgress = (received / total).clamp(0.02, 0.96);
              final mbDone = (received / (1024 * 1024)).toStringAsFixed(1);
              final mbTotal = (total / (1024 * 1024)).toStringAsFixed(1);
              _updateStatusText = 'Downloading APK: $mbDone / $mbTotal MB';
            });
          }
        },
      );

      if (!await apkFile.exists()) {
        throw Exception('APK file was not saved on device.');
      }
      final fileSize = await apkFile.length();
      if (fileSize < 1024 * 1024) {
        await apkFile.delete();
        throw Exception('Downloaded file is invalid or incomplete. Please check APK link.');
      }
      final header = await apkFile
          .openRead(0, 4)
          .fold<List<int>>(<int>[], (acc, chunk) => acc..addAll(chunk));
      final isValidZipApk = header.length >= 4 &&
          header[0] == 0x50 &&
          header[1] == 0x4B &&
          header[2] == 0x03 &&
          header[3] == 0x04;
      if (!isValidZipApk) {
        await apkFile.delete();
        throw Exception('Downloaded file is not a valid APK package.');
      }

      if (mounted) {
        setState(() {
          _updateProgress = 1.0;
          _updateStatusText = 'Opening Android Package Installer...';
        });
      }

      final installRes = await _installerChannel.invokeMethod<String>(
        'installApk',
        {'filePath': apkPath},
      );

      if (!mounted) return;
      setState(() {
        _downloadingUpdate = false;
        _updateStatusText = '';
      });

      if (installRes == 'PERMISSION_REQUIRED') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Please allow "Install unknown apps" for StreamX Prime, then tap Update Now again.',
            ),
            duration: Duration(seconds: 6),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _downloadingUpdate = false;
          _updateStatusText = '';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Update error: $e'),
            duration: const Duration(seconds: 6),
          ),
        );
      }
    }
  }

  Future<void> _runSetup({
    bool force = false,
    bool retryFailedOnly = false,
  }) async {
    if (mounted) {
      setState(() {
        _setup = true;
      });
    }
    await StreamXSetupManager.instance.runFullOrResume(
      ref: ref,
      force: force,
      retryFailedOnly: retryFailedOnly,
    );
    if (!mounted) return;
    final snap = StreamXSetupManager.instance.state.value;
    if (snap.allVerifiedComplete) {
      await Future.delayed(const Duration(milliseconds: 900));
      if (mounted) {
        setState(() {
          _setup = false;
        });
      }
    }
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
    final done = prefs.getBool('streamx_setup_v14_verified_done') ?? false;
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
    final done = prefs.getBool('streamx_setup_v14_verified_done') ?? false;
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
          child: ValueListenableBuilder<StreamXSetupSnapshot>(
            valueListenable: StreamXSetupManager.instance.state,
            builder: (context, snap, _) {
              final engineOrder = ['SkyStream', 'CloudStream', 'Nuvio', 'Stremio'];
              String activeItem = snap.activeBanner;
              for (final name in engineOrder) {
                final m = snap.engines[name];
                if (m != null && m.phase == EngineRunPhase.installing && m.currentItem.isNotEmpty) {
                  activeItem = '$name: ${m.currentItem}';
                  break;
                }
              }

              Color phaseColor(EngineRunPhase p, int failed) => switch (p) {
                    EngineRunPhase.completed => const Color(0xFF00E676),
                    EngineRunPhase.installing => const Color(0xFF00E5FF),
                    EngineRunPhase.partial => failed > 0 ? Colors.orangeAccent : const Color(0xFF00E676),
                    EngineRunPhase.pending => Colors.white54,
                  };

              return SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: _logo(84)),
                    const SizedBox(height: 12),
                    const Text(
                      'STREAMX PRIME',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      snap.activeBanner,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFFFFF00),
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Overall Verified Progress',
                          style: TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                        Text(
                          '${(snap.progress * 100).round()}%',
                          style: const TextStyle(
                            color: Color(0xFF00E5FF),
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: snap.isRunning && snap.totalDiscovered == 0 ? null : snap.progress,
                        minHeight: 11,
                        backgroundColor: Colors.white12,
                        color: const Color(0xFF00E5FF),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Column(
                        children: engineOrder.map((name) {
                          final m = snap.engines[name] ?? EngineSetupMetrics(engineName: name);
                          final col = phaseColor(m.phase, m.failed);
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                Icon(
                                  m.phase == EngineRunPhase.completed
                                      ? Icons.check_circle_rounded
                                      : m.phase == EngineRunPhase.installing
                                          ? Icons.sync_rounded
                                          : m.phase == EngineRunPhase.partial
                                              ? Icons.warning_amber_rounded
                                              : Icons.schedule_rounded,
                                  color: col,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '$name: ${m.statusLabel}',
                                        style: TextStyle(
                                          color: col,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (m.currentItem.isNotEmpty)
                                        Text(
                                          m.currentItem,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white60,
                                            fontSize: 11,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Text(
                                  '${m.installed}/${m.discovered}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Total plugins discovered: ${snap.totalDiscovered}',
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Successfully installed: ${snap.totalInstalled}',
                            style: const TextStyle(
                              color: Color(0xFF00E676),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Currently installing: $activeItem',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 12),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Failed installations: ${snap.totalFailed}',
                            style: TextStyle(
                              color: snap.totalFailed > 0 ? Colors.orangeAccent : Colors.white70,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Remaining installations: ${snap.totalRemaining}',
                            style: const TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                          if (snap.totalUnavailable > 0) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Unavailable repositories: ${snap.totalUnavailable}',
                              style: const TextStyle(color: Colors.white54, fontSize: 11),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (!snap.isRunning && snap.isFinished && !snap.allVerifiedComplete) ...[
                      const SizedBox(height: 16),
                      if (snap.totalFailed > 0)
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFFFFF00),
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: () => _runSetup(retryFailedOnly: true),
                          icon: const Icon(Icons.refresh_rounded),
                          label: Text(
                            'Retry Failed Installations (${snap.totalFailed})',
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white38),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                        onPressed: () async {
                          await StreamXSetupManager.instance.markSkippedOrAccepted();
                          if (mounted) {
                            setState(() {
                              _setup = false;
                            });
                          }
                        },
                        child: const Text('Continue to StreamX Prime'),
                      ),
                    ],
                  ],
                ),
              );
            },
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
                if (_updateStatusText.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    _updateStatusText,
                    style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ],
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
