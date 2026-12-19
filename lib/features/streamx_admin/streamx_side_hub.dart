import 'package:url_launcher/url_launcher.dart';
import 'dart:async';
import 'streamx_firebase_service.dart';
// ignore_for_file: deprecated_member_use, use_build_context_synchronously, unused_import
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vlc_player/vlc_player.dart';
import '../home/presentation/home_provider.dart';

typedef StrMap = Map<String, String>;
typedef DynMap = Map<String, dynamic>;

class StreamXSideHubOverlay extends ConsumerStatefulWidget {
  final Widget child;
  const StreamXSideHubOverlay({super.key, required this.child});
  @override
  ConsumerState<StreamXSideHubOverlay> createState() => _StreamXSideHubOverlayState();
}

class _StreamXSideHubOverlayState extends ConsumerState<StreamXSideHubOverlay> with WidgetsBindingObserver {
  bool _menuOpen = false;
  bool _showInlinePin = false;
  final TextEditingController _inlinePinCtrl = TextEditingController();
  bool _panelOpen = false;
  bool _bgMusic = true;
  bool _aiSub = true;
  bool _voiceBoost = true;
  bool _full = false;
  int _tab = 0;
  String _cat = 'All', _q = '';
  VlcPlayerController? _vlc;

  StrMap? _active;
  String _tvStatus = 'idle'; // idle | loading | playing | error
  String _tvErrorReason = '';
  Timer? _tvTimeoutTimer;
  VoidCallback? _tvListener;
  final _roomCtrl = TextEditingController(text: 'SX786');
  final _chatCtrl = TextEditingController();
  final _titleCtrl = TextEditingController(text: 'StreamX Prime Cinema');
  List<DynMap> _msgs = [];

  final List<StrMap> _channels = [
    {'name': 'HarPal Geo HD', 'cat': 'Pakistan', 'url': 'https://jk3lz82elw79-hls-live.5centscdn.com/harPalGeo/955ad3298db330b5ee880c2c9e6f23a0.sdp/playlist.m3u8'},
    {'name': 'ARY News Live', 'cat': 'Pakistan', 'url': 'https://cdn07lhr.tamashaweb.com:8087/jazzauth/vsat-arynews-abr/live/vsat-arynews-H/chunks_dvr_timeshift-0-3600.m3u8'},
    {'name': '92 News HD', 'cat': 'Pakistan', 'url': 'http://92news.vdn.dstreamone.net/92newshd/92hd/playlist.m3u8'},
    {'name': 'Madani Channel Urdu', 'cat': 'Pakistan', 'url': 'https://streaming.madanichannel.tv/static/streaming-playlists/hls/b9790f10-cb0d-4e30-82bf-84a756234e58/master.m3u8'},
    {'name': 'Makkah Live 24/7', 'cat': 'Saudi Arabia', 'url': 'https://cdn-globecast.akamaized.net/live/eds/saudi_quran/hls_roku/index.m3u8'},
    {'name': 'Madinah Live 24/7', 'cat': 'Saudi Arabia', 'url': 'https://cdn-globecast.akamaized.net/live/eds/saudi_sunnah/hls_roku/index.m3u8'},
    {'name': 'Aaj Tak India', 'cat': 'India', 'url': 'https://aajtaklive-amd.akamaized.net/hls/live/2014416/aajtak/aajtaklive/live_720p/chunks.m3u8'},
    {'name': 'India TV Live', 'cat': 'India', 'url': 'https://pl-indiatvnews.akamaized.net/out/v1/db79179b608641ceaa5a4d0dd0dca8da/index.m3u8'},
    {'name': 'Al Jazeera English', 'cat': 'UAE / World', 'url': 'https://live-hls-web-aje.getaj.net/AJE/index.m3u8'},
    {'name': 'Sky News UK', 'cat': 'UK / USA', 'url': 'https://skynewsau-live.akamaized.net/hls/live/2002689/skynewsau-extra1/master.m3u8'},
    {'name': 'TRT World Live', 'cat': 'UAE / World', 'url': 'https://tv-trtworld.medya.trt.com.tr/master.m3u8'},
    {'name': 'Red Bull TV Sports', 'cat': 'Sports', 'url': 'https://rbmn-live.akamaized.net/hls/live/590964/BoRB-AT/master.m3u8'},
    {'name': 'Kids Cartoons 24/7', 'cat': 'Kids', 'url': 'https://streams2.sofast.tv/ptnr-yupptv/title-BABY-SHARK-TV-ENG_yupptv/v1/master/611d79b11b77e2f571934fd80ca1413453772ac7/c8d16117-783e-4631-b504-39e74595289b/manifest.m3u8'},
    {'name': 'Bollywood Hits FM', 'cat': 'Music', 'url': 'https://stream.zeno.fm/0r0xa792kwzuv'},
    {'name': 'PTV Sports HD', 'cat': 'Sports', 'url': 'http://103.250.28.74:8000/play/a019/index.m3u8'},
    {'name': 'PK Sports HD', 'cat': 'Sports', 'url': 'https://lbgo.bozztv.com/ssh101/ssh101/pksportshd/playlist.m3u8'},
    {'name': 'Hum TV HD', 'cat': 'Pakistan', 'url': 'https://g4wlkwx8l23a-hls-live.5centscdn.com/HUM/271ddf829afeece44d8732757fba1a66.sdp/playlist_dvr.m3u8'},
    {'name': 'Punjabi & Qawwali Radio', 'cat': 'Music', 'url': 'https://stream.zeno.fm/f3wvbbqmdg8uv'},
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadHub();
  }

  @override
  void dispose() {
    _tvTimeoutTimer?.cancel();
    if (_vlc != null && _tvListener != null) {
      _vlc!.removeListener(_tvListener!);
    }
    WidgetsBinding.instance.removeObserver(this);
    _vlc?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _vlc != null && _bgMusic) _vlc!.play();
  }

  Future<void> _loadHub() async {
    try {
      final res = await Dio().get('${StreamXFirebaseService.baseUrl}/hub.json');
      if (res.data is Map && res.data['channels'] is List) {
        for (final item in (res.data['channels'] as List)) {
          if (item is Map) {
            _channels.insert(0, {
              'name': '${item['name'] ?? 'Live'}',
              'cat': '${item['cat'] ?? 'UAE / World'}',
              'url': '${item['url'] ?? ''}',
            });
          }
        }
      }
    } catch (_) {}
    final playlists = <String, String>{
      'Pakistan': 'https://iptv-org.github.io/iptv/countries/pk.m3u',
      'Pak & Urdu Live': 'https://iptv-org.github.io/iptv/languages/urd.m3u',
      'PTV & Live Sports': 'https://iptv-org.github.io/iptv/categories/sports.m3u',
      'India & Hindi': 'https://iptv-org.github.io/iptv/countries/in.m3u',
      'Hindi Live': 'https://iptv-org.github.io/iptv/languages/hin.m3u',
      'Kids & Cartoons': 'https://iptv-org.github.io/iptv/categories/kids.m3u',
      'Animation 24/7': 'https://iptv-org.github.io/iptv/categories/animation.m3u',
      'Free-TV HD Global': 'https://raw.githubusercontent.com/Free-TV/IPTV/master/playlist.m3u8',
      'Saudi Arabia': 'https://iptv-org.github.io/iptv/countries/sa.m3u',
      'UAE / World': 'https://iptv-org.github.io/iptv/countries/ae.m3u',
      'UK / USA': 'https://iptv-org.github.io/iptv/countries/gb.m3u',
      'USA': 'https://iptv-org.github.io/iptv/countries/us.m3u',
      'Turkey': 'https://iptv-org.github.io/iptv/countries/tr.m3u',
      'Canada': 'https://iptv-org.github.io/iptv/countries/ca.m3u',
      'Movies': 'https://iptv-org.github.io/iptv/categories/movies.m3u',
      'News': 'https://iptv-org.github.io/iptv/categories/news.m3u',
      'Music': 'https://iptv-org.github.io/iptv/categories/music.m3u',
      'All World': 'https://iptv-org.github.io/iptv/index.country.m3u',
    };
    final seenUrls = _channels.map((c) => c['url'] ?? '').toSet();
    await Future.wait(playlists.entries.map((entry) async {
      try {
        final r = await Dio()
            .get<String>(entry.value)
            .timeout(const Duration(seconds: 9));
        final lines = (r.data ?? '').split('\n');
        String? curName;
          String? curUa;
          String? curRef;
        int added = 0;
        final maxPerList = entry.key == 'All World' ? 120 : 60;
        for (final raw in lines) {
          final line = raw.trim();
          if (line.startsWith('#EXTINF:')) {
            final idx = line.lastIndexOf(',');
            curName = idx != -1 ? line.substring(idx + 1).trim() : 'Live TV';
            curUa = null;
            curRef = null;
          } else if (line.toLowerCase().startsWith('#extvlcopt:http-user-agent=')) {
            curUa = line.substring('#extvlcopt:http-user-agent='.length).trim();
          } else if (line.toLowerCase().startsWith('#extvlcopt:http-referrer=')) {
            curRef = line.substring('#extvlcopt:http-referrer='.length).trim();
          } else if (line.toLowerCase().startsWith('#extvlcopt:http-referer=')) {
            curRef = line.substring('#extvlcopt:http-referer='.length).trim();
          } else if (line.startsWith('http') && curName != null) {
            final lowUrl = line.toLowerCase();
          if (!lowUrl.endsWith('.html') && !lowUrl.endsWith('.php') && !lowUrl.contains('youtube.com') && seenUrls.add(line)) {
              final _ua = curUa ?? '';
              final _rf = curRef ?? '';
              final ei = _channels.indexWhere((e) => (e['name'] ?? '').toLowerCase() == curName!.toLowerCase());
              if (ei != -1) {
                if ((_channels[ei]['backup'] ?? '').isEmpty) {
                  _channels[ei] = {..._channels[ei], 'backup': line, if (_ua.isNotEmpty) 'bua': _ua, if (_rf.isNotEmpty) 'bref': _rf};
                }
              } else {
                _channels.add({'name': curName, 'cat': entry.key, 'url': line, if (_ua.isNotEmpty) 'ua': _ua, if (_rf.isNotEmpty) 'ref': _rf});
              }
              added++;
            }
            curName = null;
            curUa = null;
            curRef = null;
            if (added >= maxPerList) break;
          }
        }
        if (mounted) setState(() {});
    } catch (_) {}
  }));
  int chScore(StrMap c) {
    final n = (c['name'] ?? '').toLowerCase();
    if (n.contains('ptv sports') || n.contains('a sports') || n.contains('geo super') ||
        n.contains('ten sports') || n.contains('willow') || n.contains('star sports') ||
        n.contains('sony ten')) return 0;
    if (n.contains('geo') || n.contains('ary') || n.contains('hum') || n.contains('bol') ||
        n.contains('samaa') || n.contains('dunya') || n.contains('express') || n.contains('ptv')) return 1;
    if (n.contains('cartoon') || n.contains('nick') || n.contains('pogo') || n.contains('disney')) return 2;
    return 3;
  }
  _channels.sort((a, b) => chScore(a).compareTo(chScore(b)));
  if (mounted) setState(() {});
}

  String _classifyTvError(String rawUrl, VlcPlayerValue v) {
    final u = rawUrl.toLowerCase();
    if (!u.startsWith('http://') && !u.startsWith('https://')) {
      return 'Unsupported stream';
    }
    if (u.endsWith('.html') || u.endsWith('.php')) {
      return 'Unsupported stream';
    }
    if (v.hasError) {
      return 'Channel unavailable';
    }
    return 'Network error';
  }

  Future<void> _play(StrMap ch) async {
    final old = _vlc;
    final oldListener = _tvListener;
    _tvTimeoutTimer?.cancel();
    if (old != null && oldListener != null) {
      old.removeListener(oldListener);
    }
    final rawUrl = (ch['url'] ?? '').trim();
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || (!uri.isScheme('http') && !uri.isScheme('https'))) {
      setState(() {
        _active = ch;
        _vlc = null;
        _tvStatus = 'error';
        _tvErrorReason = 'Unsupported stream';
      });
      old?.dispose();
      return;
    }

    final _tvHdr = <String, String>{};
      final _chUa = (ch['ua'] ?? '').trim();
      final _chRf = (ch['ref'] ?? '').trim();
      _tvHdr['User-Agent'] = _chUa.isNotEmpty ? _chUa : 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120.0 Mobile Safari/537.36';
      if (_chRf.isNotEmpty) _tvHdr['Referer'] = _chRf;
      final ctrl = VlcPlayerController(
        mediaSource: VlcMediaSource(uri: uri, isLive: true, httpHeaders: _tvHdr),
        autoPlay: true,
      );

    void listener() {
      if (!mounted || _vlc != ctrl) return;
      final v = ctrl.value;
      if (v.isPlaying && !v.hasError) {
        _tvTimeoutTimer?.cancel();
        if (_tvStatus != 'playing') {
          setState(() {
            _tvStatus = 'playing';
            _tvErrorReason = '';
          });
        }
      } else if (v.hasError) {
        _tvTimeoutTimer?.cancel();
                final bak = (ch['backup'] ?? '').trim(); if (bak.isNotEmpty && bak != rawUrl) { _play({'name': ch['name'] ?? 'Live', 'cat': ch['cat'] ?? 'Live', 'url': bak, 'ua': ch['bua'] ?? '', 'ref': ch['bref'] ?? ''}); return; } if (_tvStatus != 'error') { setState(() { _tvStatus = 'error'; _tvErrorReason = _classifyTvError(rawUrl, v); }); }
      }
    }

    _tvListener = listener;
    ctrl.addListener(listener);

    _tvTimeoutTimer = Timer(const Duration(seconds: 6), () {
      if (!mounted || _vlc != ctrl) return;
      if (_tvStatus != 'playing') {
        final bak = (ch['backup'] ?? '').trim(); if (bak.isNotEmpty && bak != rawUrl) { _play({'name': ch['name'] ?? 'Live', 'cat': ch['cat'] ?? 'Live', 'url': bak}); return; }
        final alt = _channels.where((c) => (c['cat'] == ch['cat']) && (c['url'] != rawUrl) && ((c['url'] ?? '').startsWith('http'))).toList(); if (alt.isNotEmpty) { _play(alt.first); return; } setState(() { _tvStatus = 'error'; _tvErrorReason = 'Stream offline - tap S2/S3'; });
      }
    });

    setState(() {
      _active = ch;
      _vlc = ctrl;
      _tvStatus = 'loading';
      _tvErrorReason = '';
    });
    if (old != null) { Future.delayed(const Duration(milliseconds: 300), () => old.dispose()); }
  }

  Future<void> _toggleFull() async {
    setState(() => _full = !_full);
    if (_full) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
  }

  Future<void> _syncParty() async {
    final r = _roomCtrl.text.trim();
    if (r.isEmpty) return;
    await StreamXFirebaseService.instance.createOrUpdateWatchParty(r, {
      'title': _titleCtrl.text.trim(),
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    });
    final d = await StreamXFirebaseService.instance.getWatchParty(r);
    if (!mounted || d == null) return;
    final list = <DynMap>[];
    if (d['chat'] is Map) {
      (d['chat'] as Map).forEach((_, v) {
        if (v is Map) list.add(DynMap.from(v));
      });
      list.sort((a, b) => ((a['ts'] as num?) ?? 0).compareTo((b['ts'] as num?) ?? 0));
    }
    setState(() {
      if ('${d['title'] ?? ''}'.isNotEmpty) _titleCtrl.text = '${d['title']}';
      _msgs = list;
    });
  }

  Future<void> _sendMsg() async {
    final r = _roomCtrl.text.trim(), t = _chatCtrl.text.trim();
    if (r.isEmpty || t.isEmpty) return;
    _chatCtrl.clear();
    final who = StreamXFirebaseService.instance.isAdmin
        ? 'Tariq (Admin)'
        : '${StreamXFirebaseService.instance.currentUserData['name'] ?? 'Friend'}';
    await StreamXFirebaseService.instance.postWatchPartyMessage(r, who, t);
    await _syncParty();
  }

  void _refreshHome() {
    setState(() {});
    try {
      ref.invalidate(homeDataProvider);
    } catch (_) {}
  }

  Future<void> _showAdmin18LockDialog() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A24),
        title: const Text('18+ Option Locked', style: TextStyle(color: Colors.white)),
        content: const Text(
          'Your 18+ option is locked by Admin.\n'
          'Please contact Admin / Support Team to enable it.\n\n'
          'Support: 03296242076',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          TextButton.icon(
            onPressed: () { launchUrl(Uri.parse('tel:03296242076'), mode: LaunchMode.externalApplication); },
            icon: const Icon(Icons.call),
            label: const Text('Call'),
          ),
          TextButton.icon(
            onPressed: () {
              final msg = Uri.encodeComponent('Assalam-o-Alaikum! Mera StreamX Prime 18+ option band hai, baraye meharbani enable kar dein.');
              launchUrl(Uri.parse('https://wa.me/${StreamXFirebaseService.supportWhatsapp}?text=$msg'), mode: LaunchMode.externalApplication);
            },
            icon: const Icon(Icons.chat),
            label: const Text('WhatsApp'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleFamilyToggle(bool val) async {
    final fb = StreamXFirebaseService.instance;
    if (val) {
      await fb.setFamilyMode(true);
      await fb.unlock18PlusOnHome(false);
      if (mounted) setState(() => _showInlinePin = false);
      _refreshHome();
      return;
    }
    if (!fb.canAccess18Plus) {
      await _showAdmin18LockDialog();
      return;
    }
    if (mounted) {
      setState(() {
        _inlinePinCtrl.clear();
        _showInlinePin = true;
      });
    }
  }

  Future<void> _submitInlinePin() async {
    final fb = StreamXFirebaseService.instance;
    if (!fb.canAccess18Plus) {
      if (mounted) setState(() => _showInlinePin = false);
      _inlinePinCtrl.clear();
      await _showAdmin18LockDialog();
      return;
    }
    final entered = _inlinePinCtrl.text.trim();
    if (entered.length < 4) return;
    if (!fb.hasCustomFamilyPin) {
      await fb.setCustomFamilyPin(entered);
      await fb.setFamilyMode(false);
      await fb.unlock18PlusOnHome(true);
      if (mounted) setState(() => _showInlinePin = false);
      _refreshHome();
      return;
    }
    if (fb.verifyFamilyPin(entered)) {
      await fb.setFamilyMode(false);
      await fb.unlock18PlusOnHome(true);
      if (mounted) setState(() => _showInlinePin = false);
      _refreshHome();
    }
  }

  @override
  Widget build(BuildContext context) {
    final fb = StreamXFirebaseService.instance;
    final list = _channels
        .where((c) => (_cat == 'All' || c['cat'] == _cat) && (_q.isEmpty || c['name']!.toLowerCase().contains(_q.toLowerCase())))
        .toList();

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: [
          widget.child,
          // Compact side handle
          if (!_menuOpen && !_panelOpen)
            Positioned(
              right: 0,
              top: MediaQuery.of(context).size.height * 0.44,
              child: GestureDetector(
                onTap: () => setState(() => _menuOpen = true),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xE60B0F19),
                    borderRadius: const BorderRadius.horizontal(left: Radius.circular(14)),
                    border: Border.all(color: const Color(0xFF00E5FF), width: 1.3),
                  ),
                  child: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.apps_rounded, color: Color(0xFFFFFF00), size: 16),
                      SizedBox(height: 3),
                      Icon(Icons.live_tv_rounded, color: Color(0xFF00E5FF), size: 14),
                    ],
                  ),
                ),
              ),
            ),

          // Bottom Glass Quick Hub Menu
          if (_menuOpen)
            Positioned.fill(
              child: Material(
          type: MaterialType.transparency,
          child: GestureDetector(
                onTap: () => setState(() => _menuOpen = false),
                child: Container(
                  color: Colors.black54,
                  alignment: Alignment.bottomCenter,
                  child: GestureDetector(
                    onTap: () {},
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
                      decoration: BoxDecoration(
                        color: const Color(0xF20D1322),
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                        border: Border.all(color: const Color(0xFF00E5FF), width: 1.2),
                      ),
                      child: SafeArea(
                        top: false,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.auto_awesome_rounded, color: Color(0xFFFFFF00), size: 22),
                                const SizedBox(width: 8),
                                const Expanded(
                                  child: Text(
                                    'StreamX Prime • Quick Hub',
                                    style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900),
                                  ),
                                ),
                                IconButton(
                                  onPressed: () => setState(() => _menuOpen = false),
                                  icon: const Icon(Icons.close, color: Colors.white70),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            // Family Mode Switch
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF151E33),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: fb.familyModeOn ? const Color(0xFF10B981) : Colors.redAccent),
                              ),
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        fb.familyModeOn ? Icons.family_restroom_rounded : Icons.lock_open_rounded,
                                        color: fb.familyModeOn ? const Color(0xFF10B981) : Colors.redAccent,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              fb.familyModeOn ? 'Family Mode: ON (Safe)' : 'Family Mode: OFF',
                                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                                            ),
                                            Text(
                                              fb.familyModeOn ? '18+ content is hidden' : '18+ VIP button unlocked below',
                                              style: const TextStyle(color: Colors.white60, fontSize: 11),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Switch(
                                        value: fb.familyModeOn,
                                        activeColor: const Color(0xFF10B981),
                                        onChanged: _handleFamilyToggle,
                                      ),
                                    ],
                                  ),
                  if (_showInlinePin && fb.familyModeOn)
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 40,
                              child: TextField(
                                controller: _inlinePinCtrl,
                                keyboardType: TextInputType.number,
                                obscureText: true,
                                style: const TextStyle(color: Colors.white, fontSize: 13),
                                decoration: InputDecoration(
                                  hintText: fb.hasCustomFamilyPin
                                      ? 'Enter Your PIN'
                                      : 'Create 4-Digit PIN',
                                  hintStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                                  filled: true,
                                  fillColor: Colors.white10,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: _submitInlinePin,
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF00E5FF),
                              foregroundColor: Colors.black,
                            ),
                            child: Text(
                              fb.hasCustomFamilyPin ? 'Unlock 18+' : 'Save & Unlock',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                                  if (!fb.familyModeOn) ...[
                                    const Divider(color: Colors.white12),
                                    SizedBox(
                                      width: double.infinity,
                                      child: ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: fb.show18PlusOnHome ? Colors.greenAccent : Colors.redAccent,
                                          foregroundColor: Colors.black,
                                        ),
                                        onPressed: () {
                                          if (!fb.canAccess18Plus) {
      _showAdmin18LockDialog();
      return;
    }
                                          fb.unlock18PlusOnHome(!fb.show18PlusOnHome);
                                          _refreshHome();
                                          setState(() => _menuOpen = false);
                                        },
                                        icon: const Icon(Icons.eighteen_up_rating_rounded),
                                        label: Text(
                                          fb.show18PlusOnHome ? 'Exit 18+ Mode (Back to Normal)' : 'Open 18+ VIP Only on Home',
                                          style: const TextStyle(fontWeight: FontWeight.w900),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            // Quick Action Grid
                            GridView.count(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              crossAxisCount: 2,
                              mainAxisSpacing: 10,
                              crossAxisSpacing: 10,
                              childAspectRatio: 2.7,
                              children: [
                                _hubTile(Icons.live_tv_rounded, 'All-Country Live TV', const Color(0xFF00E5FF), () {
                                  setState(() {
                                    _menuOpen = false;
                                    _panelOpen = true;
                                    _tab = 0;
                                  });
                                }),
                                _hubTile(Icons.headphones_rounded, 'Music & Qawwali', const Color(0xFFFFFF00), () {
                                  fb.unlock18PlusOnHome(false);
                                  fb.setHomeCategory('Music');
                                  _refreshHome();
                                  setState(() => _menuOpen = false);
                                }),
                                _hubTile(Icons.groups_rounded, 'Watch Party', const Color(0xFF10B981), () {
                                  setState(() {
                                    _menuOpen = false;
                                    _panelOpen = true;
                                    _tab = 2;
                                  });
                                }),
                                _hubTile(Icons.auto_fix_high_rounded, 'Prime AI Tools', const Color(0xFFA855F7), () {
                                  setState(() {
                                    _menuOpen = false;
                                    _panelOpen = true;
                                    _tab = 3;
                                  });
                                }),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            ),
// Full Panel for Live TV / Music Radio / Watch Party / AI Tools
          if (_panelOpen)
            Positioned.fill(
              child: Material(
                color: const Color(0xFF080B14),
                child: SafeArea(
                  child: Column(
                    children: [
                      if (!_full)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        color: const Color(0xFF111827),
                        child: Row(
                          children: [
                            const Icon(Icons.live_tv_rounded, color: Color(0xFFFFFF00), size: 22),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'StreamX Prime • All-Country Live TV',
                                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                              ),
                            ),
                            IconButton(
                              onPressed: () {
                                if (_full) _toggleFull();
                                setState(() => _panelOpen = false);
                              },
                              icon: const Icon(Icons.close, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                      if (_active != null)
                        Container(
                          height: _full ? MediaQuery.of(context).size.height - MediaQuery.of(context).padding.vertical : 225,
                          color: Colors.black,
                          child: Stack(
                            children: [
                    if (_vlc != null)
                      Positioned.fill(
                        child: VlcPlayer(
                          key: ValueKey(_vlc),
                          controller: _vlc!,
                          fit: VlcVideoFit.contain,
                        ),
                      ),
                    if (_tvStatus == 'loading')
                      Positioned.fill(
                        child: IgnorePointer(
                          child: Center(
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 24),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.78),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFF00E5FF)),
                              ),
                              child: const Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: Color(0xFF00E5FF),
                                    ),
                                  ),
                                  SizedBox(height: 6),
                                  Text(
                                    'Connecting to channel server...',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (_tvStatus == 'error')
                      Positioned.fill(
                        child: Container(
                          color: Colors.black.withValues(alpha: 0.88),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          child: Center(
                            child: SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.error_outline_rounded,
                                      color: Colors.redAccent, size: 28),
                                  const SizedBox(height: 6),
                                  const Text(
                                    'یہ چینل اس وقت دستیاب نہیں ہے۔ براہِ کرم کوئی دوسرا چینل استعمال کریں۔',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    _tvErrorReason.isNotEmpty
                                        ? 'Reason: $_tvErrorReason'
                                        : 'Channel unavailable',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Color(0xFFFFFF00),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 6,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(0xFF00E5FF),
                                          foregroundColor: Colors.black,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 6),
                                        ),
                                        onPressed: () {
                                          if (_active != null) _play(_active!);
                                        },
                                        icon: const Icon(Icons.refresh_rounded, size: 16),
                                        label: const Text('Retry',
                                            style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 12)),
                                      ),
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: Colors.white,
                                          side: const BorderSide(color: Colors.white54),
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 6),
                                        ),
                                        onPressed: () {
                                          if (_full) _toggleFull();
                                          _tvTimeoutTimer?.cancel();
                                          _vlc?.dispose();
                                          setState(() {
                                            _vlc = null;
                                            _active = null;
                                            _tvStatus = 'idle';
                                            _tvErrorReason = '';
                                          });
                                        },
                                        icon: const Icon(Icons.list_alt_rounded, size: 16),
                                        label: const Text('Select Another Channel',
                                            style: TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 12)),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                                left: 10,
                                top: 8,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                                  child: Text(
                                    'LIVE: ${_active!['name']}',
                                    style: const TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.bold, fontSize: 12),
                                  ),
                                ),
                              ),
                              Positioned(
                                right: 6,
                                bottom: 6,
                                child: Row(
                                  children: [
                                    for (final srv in [
                        MapEntry('S1', _active!['url'] ?? ''),
                        MapEntry('S2', _active!['backup'] ?? 'https://d35j504z0x2vu2.cloudfront.net/v1/master/0bc8e8376bd8417a1b6761138aa41c26c7309312/bollywood-hd/manifest.m3u8'),
                        MapEntry('S3', 'https://live-hls-web-aje.getaj.net/AJE/index.m3u8'),
                      ])
                        if (srv.value.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: InkWell(
                              onTap: () => _play({'name': _active!['name'] ?? 'Live', 'cat': _active!['cat'] ?? 'Live', 'url': srv.value}),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: (_active!['url'] == srv.value) ? const Color(0xFF00E5FF) : Colors.black87,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(srv.key, style: TextStyle(color: (_active!['url'] == srv.value) ? Colors.black : Colors.white, fontSize: 10, fontWeight: FontWeight.w900)),
                              ),
                            ),
                          ),
                      IconButton(
                        onPressed: _toggleFull,
                                      icon: Icon(_full ? Icons.fullscreen_exit : Icons.fullscreen, color: Colors.white),
                                    ),
                                    IconButton(
                                      onPressed: () {
                                        _vlc?.dispose();
                                        setState(() {
                                          _vlc = null;
                                          _active = null;
                                        });
                                      },
                                      icon: const Icon(Icons.stop_circle, color: Colors.redAccent),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Row(
                          children: [
                            _chip(0, 'All-Country Live TV'),
                            _chip(1, 'Screen-Off Radio'),
                            _chip(2, 'Watch Party'),
                            _chip(3, 'Prime AI Tools'),
                          ],
                        ),
                      ),
                      if (!_full) Expanded(child: _body(list)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _hubTile(IconData icon, String title, Color accent, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF151E33),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              Icon(icon, color: accent, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _chip(int i, String t) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          selected: _tab == i,
          onSelected: (_) => setState(() => _tab = i),
          selectedColor: const Color(0xFF00E5FF),
          backgroundColor: const Color(0xFF151E33),
          label: Text(
            t,
            style: TextStyle(color: _tab == i ? Colors.black : Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
          ),
        ),
      );

  Widget _body(List<StrMap> list) {
    if (_tab == 0) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: TextField(
              style: const TextStyle(color: Colors.white),
              onChanged: (v) => setState(() => _q = v),
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Search Pakistan, India, Saudi, UAE, UK, Sports...',
                hintStyle: TextStyle(color: Colors.white54),
                prefixIcon: Icon(Icons.search, color: Color(0xFF00E5FF)),
              ),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: ['All', 'Pakistan', 'India', 'Saudi Arabia', 'UAE / World', 'UK / USA', 'Sports', 'Kids', 'Music']
                  .map((c) => Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          selected: _cat == c,
                          label: Text(c, style: const TextStyle(fontSize: 12)),
                          selectedColor: const Color(0xFFFFFF00),
                          onSelected: (_) => setState(() => _cat = c),
                        ),
                      ))
                  .toList(),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: list.length,
              itemBuilder: (_, i) => ListTile(
                dense: true,
                leading: const Icon(Icons.play_circle_fill, color: Color(0xFF00E5FF)),
                title: Text(list[i]['name']!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                subtitle: Text('${list[i]['cat']} • Plays Inside App', style: const TextStyle(color: Color(0xFFFFFF00), fontSize: 11)),
                onTap: () => _play(list[i]),
              ),
            ),
          ),
        ],
      );
    }
    if (_tab == 1) {
      final mList = _channels.where((c) => c['cat'] == 'Music').toList();
      return ListView(
        padding: const EdgeInsets.all(12),
        children: [
          SwitchListTile(
            title: const Text('Screen-Off Background Music', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            value: _bgMusic,
            onChanged: (v) => setState(() => _bgMusic = v),
          ),
          ...mList.map((m) => ListTile(
                leading: const Icon(Icons.headphones, color: Color(0xFFFFFF00)),
                title: Text(m['name']!, style: const TextStyle(color: Colors.white)),
                onTap: () => _play(m),
              )),
        ],
      );
    }
    if (_tab == 2) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _roomCtrl,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(labelText: 'Room Code'),
                  ),
                ),
                ElevatedButton(onPressed: _syncParty, child: const Text('Sync')),
                IconButton(
                  onPressed: () => Clipboard.setData(ClipboardData(text: _roomCtrl.text)),
                  icon: const Icon(Icons.copy, color: Color(0xFFFFFF00)),
                ),
              ],
            ),
            TextField(
              controller: _titleCtrl,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(labelText: 'Movie Name'),
            ),
            Expanded(
              child: ListView(
                children: _msgs
                    .map((m) => Padding(
                          padding: const EdgeInsets.all(4),
                          child: Text('${m['sender']}: ${m['text']}', style: const TextStyle(color: Colors.white)),
                        ))
                    .toList(),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _chatCtrl,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(hintText: 'Live chat...'),
                  ),
                ),
                IconButton(
                  onPressed: _sendMsg,
                  icon: const Icon(Icons.send, color: Color(0xFF00E5FF)),
                ),
              ],
            ),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        SwitchListTile(
          title: const Text('AI Urdu / Hindi Subtitles', style: TextStyle(color: Colors.white)),
          value: _aiSub,
          onChanged: (v) => setState(() => _aiSub = v),
        ),
        SwitchListTile(
          title: const Text('Night Dialogue Voice Boost', style: TextStyle(color: Colors.white)),
          value: _voiceBoost,
          onChanged: (v) => setState(() => _voiceBoost = v),
        ),
        const ListTile(
          leading: Icon(Icons.security, color: Colors.greenAccent),
          title: Text('Zero-Reset Persistent Vault Active', style: TextStyle(color: Colors.white)),
        ),
      ],
    );
  }
}
