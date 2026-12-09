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
  bool _open = false;
  bool _bgMusic = true;
  bool _aiSub = true;
  bool _voiceBoost = true;
  bool _full = false;
  int _tab = 0;
  String _cat = 'All', _q = '';
  VlcPlayerController? _vlc;
  StrMap? _active;
  final _roomCtrl = TextEditingController(text: 'SX786');
  final _chatCtrl = TextEditingController();
  final _titleCtrl = TextEditingController(text: 'StreamX Prime Cinema');
  List<DynMap> _msgs = [];

  final List<StrMap> _channels = [
    {'name': 'Geo News Live', 'cat': 'Pakistan', 'url': 'https://jk3lz82elw79-hls-live.5centscdn.com/geonews/d0dbe915091d400bd8ee7f27f0791303.sdp/playlist.m3u8'},
    {'name': 'ARY News Live', 'cat': 'Pakistan', 'url': 'https://arynews.live/hls/arynews.m3u8'},
    {'name': 'Hum News Live', 'cat': 'Pakistan', 'url': 'https://humnews.live/hls/humnews.m3u8'},
    {'name': 'Madani Channel', 'cat': 'Pakistan', 'url': 'https://streaming.madanichannel.tv/static/streaming-playlists/hls/d3e49b76-ac06-4689-a641-9200445b647f/master.m3u8'},
    {'name': 'Makkah Live 24/7', 'cat': 'World', 'url': 'https://cdn-globecast.akamaized.net/live/eds/saudi_quran/hls_roku/index.m3u8'},
    {'name': 'Madinah Live 24/7', 'cat': 'World', 'url': 'https://cdn-globecast.akamaized.net/live/eds/saudi_sunnah/hls_roku/index.m3u8'},
    {'name': 'Aaj Tak India', 'cat': 'India', 'url': 'https://aajtaklive-amd.akamaized.net/hls/live/2014416/aajtak/aajtaklive/live_720p/chunks.m3u8'},
    {'name': 'India TV Live', 'cat': 'India', 'url': 'https://pl-indiatvnews.akamaized.net/out/v1/db79179b608641ceaa5a4d0dd0dca8da/index.m3u8'},
    {'name': 'Red Bull Sports', 'cat': 'Sports', 'url': 'https://rbmn-live.akamaized.net/hls/live/590964/BoRB-AT/master.m3u8'},
    {'name': 'Al Jazeera Live', 'cat': 'World', 'url': 'https://live-hls-web-aje.getaj.net/AJE/index.m3u8'},
    {'name': 'TRT World Live', 'cat': 'World', 'url': 'https://tv-trtworld.medya.trt.com.tr/master.m3u8'},
    {'name': 'Kids Cartoons', 'cat': 'Kids', 'url': 'https://streams2.sofast.tv/ptnr-yupptv/title-BABY-SHARK-TV-ENG_yupptv/v1/master/611d79b11b77e2f571934fd80ca1413453772ac7/c8d16117-783e-4631-b504-39e74595289b/manifest.m3u8'},
    {'name': 'Bollywood Hits', 'cat': 'Music', 'url': 'https://stream.zeno.fm/0r0xa792kwzuv'},
    {'name': 'Punjabi Beats', 'cat': 'Music', 'url': 'https://stream.zeno.fm/f3wvbbqmdg8uv'},
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadHub();
  }

  @override
  void dispose() {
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
              'cat': '${item['cat'] ?? 'World'}',
              'url': '${item['url'] ?? ''}',
            });
          }
        }
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _play(StrMap ch) async {
    final old = _vlc;
    final ctrl = VlcPlayerController(
      mediaSource: VlcMediaSource(uri: Uri.parse(ch['url']!)),
      autoPlay: true,
    );
    setState(() {
      _active = ch;
      _vlc = ctrl;
    });
    old?.dispose();
  }

  Future<void> _toggleFull() async {
    setState(() => _full = !_full);
    if (_full) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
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
      list.sort((a, b) => (a['ts'] ?? 0).compareTo(b['ts'] ?? 0));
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

  void _refreshHomeForFamilyMode() {
    setState(() {});
    try {
      ref.invalidate(homeDataProvider);
    } catch (_) {}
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
          // Compact, sleek side handle so it never covers Home Screen content
          if (!_open)
            Positioned(
              right: 0,
              top: MediaQuery.of(context).size.height * 0.44,
              child: GestureDetector(
                onTap: () => setState(() => _open = true),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 9),
                  decoration: BoxDecoration(
                    color: const Color(0xE60B0F19),
                    borderRadius: const BorderRadius.horizontal(left: Radius.circular(12)),
                    border: Border.all(color: const Color(0xFF00E5FF), width: 1.2),
                  ),
                  child: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.live_tv_rounded, color: Color(0xFFFFFC00), size: 15),
                      SizedBox(height: 2),
                      Icon(Icons.shield_rounded, color: Color(0xFF00E5FF), size: 12),
                    ],
                  ),
                ),
              ),
            ),
          if (_open)
            Positioned.fill(
              child: Material(
                color: const Color(0xFF080B14),
                child: SafeArea(
                  child: Column(
                    children: [
                      // Header
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        color: const Color(0xFF111827),
                        child: Row(
                          children: [
                            const Icon(Icons.live_tv_rounded, color: Color(0xFFFFFC00), size: 22),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'StreamX Prime • Live TV & Family Mode',
                                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                              ),
                            ),
                            IconButton(
                              onPressed: () {
                                if (_full) _toggleFull();
                                setState(() => _open = false);
                              },
                              icon: const Icon(Icons.close, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                      // In-App Live TV Video Player (No Chrome redirection!)
                      if (_vlc != null && _active != null)
                        Container(
                          height: _full ? MediaQuery.of(context).size.height * 0.72 : 205,
                          color: Colors.black,
                          child: Stack(
                            children: [
                              Center(child: VlcPlayer(controller: _vlc!)),
                              Positioned(
                                left: 10,
                                top: 8,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                                  child: Text(
                                    'LIVE IN-APP: ${_active!['name']}',
                                    style: const TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.bold, fontSize: 12),
                                  ),
                                ),
                              ),
                              Positioned(
                                right: 6,
                                bottom: 6,
                                child: Row(
                                  children: [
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
                      // Family Mode Control Card (Right below Live TV header)
                      Container(
                        margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF131B2E),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: fb.familyModeOn ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                            width: 1.2,
                          ),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Icon(
                                  fb.familyModeOn ? Icons.family_restroom_rounded : Icons.lock_open_rounded,
                                  color: fb.familyModeOn ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                                  size: 22,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        fb.familyModeOn ? 'Family Mode: ON (Safe Mode)' : 'Family Mode: OFF',
                                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                                      ),
                                      Text(
                                        fb.familyModeOn
                                            ? '18+ plugins are hidden from Home Screen'
                                            : '18+ Adult section unlocked below',
                                        style: const TextStyle(color: Colors.white60, fontSize: 11),
                                      ),
                                    ],
                                  ),
                                ),
                                Switch(
                                  value: fb.familyModeOn,
                                  activeColor: const Color(0xFF10B981),
                                  onChanged: (v) {
                                    fb.setFamilyMode(v);
                                    _refreshHomeForFamilyMode();
                                  },
                                ),
                              ],
                            ),
                            // Appears ONLY when Family Mode is turned OFF
                            if (!fb.familyModeOn) ...[
                              const Divider(color: Colors.white12, height: 10),
                              Row(
                                children: [
                                  const Icon(Icons.eighteen_up_rating_rounded, color: Colors.redAccent, size: 22),
                                  const SizedBox(width: 8),
                                  const Expanded(
                                    child: Text(
                                      '18+ Adult VIP Section',
                                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                                    ),
                                  ),
                                  ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: fb.show18PlusOnHome ? Colors.greenAccent : Colors.redAccent,
                                      foregroundColor: Colors.black,
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                    ),
                                    onPressed: () {
                                      if (!fb.canAccess18Plus) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(content: Text('18+ VIP disabled by Admin for this account')),
                                        );
                                        return;
                                      }
                                      fb.unlock18PlusOnHome(!fb.show18PlusOnHome);
                                      _refreshHomeForFamilyMode();
                                      if (fb.show18PlusOnHome) {
                                        setState(() => _open = false);
                                      }
                                    },
                                    child: Text(
                                      fb.show18PlusOnHome ? 'Active on Home ✓' : 'Open 18+ on Home',
                                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      // Navigation Chips
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Row(
                          children: [
                            _chip(0, 'All-Country Live TV'),
                            _chip(1, 'Screen-Off Music'),
                            _chip(2, 'Watch Party'),
                            _chip(3, 'Prime AI Tools'),
                          ],
                        ),
                      ),
                      Expanded(child: _body(list)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _chip(int i, String t) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          selected: _tab == i,
          onSelected: (_) => setState(() => _tab = i),
          selectedColor: const Color(0xFF00E5FF),
          backgroundColor: Colors.white10,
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
                hintText: 'Search Pakistan, India, Sports, World TV...',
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
              children: ['All', 'Pakistan', 'India', 'Sports', 'Kids', 'Music', 'World']
                  .map((c) => Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          selected: _cat == c,
                          label: Text(c, style: const TextStyle(fontSize: 12)),
                          selectedColor: const Color(0xFFFFFC00),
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
                subtitle: Text('${list[i]['cat']!} • Plays Inside App', style: const TextStyle(color: Color(0xFFFFFC00), fontSize: 11)),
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
                leading: const Icon(Icons.headphones, color: Color(0xFFFFFC00)),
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
                  icon: const Icon(Icons.copy, color: Color(0xFFFFFC00)),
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
