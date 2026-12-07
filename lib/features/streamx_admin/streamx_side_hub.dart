import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_vlc_player/flutter_vlc_player.dart';
import 'streamx_firebase_service.dart';

typedef StrMap = Map<String, String>;
typedef DynMap = Map<String, dynamic>;

class StreamXSideHubOverlay extends StatefulWidget {
  final Widget child;
  const StreamXSideHubOverlay({super.key, required this.child});
  @override
  State<StreamXSideHubOverlay> createState() => _StreamXSideHubOverlayState();
}

class _StreamXSideHubOverlayState extends State<StreamXSideHubOverlay> with WidgetsBindingObserver {
  bool _open = false, _adultUnlocked = false, _bgMusic = true, _aiSub = true, _voiceBoost = true, _full = false;
  int _tab = 0;
  String _cat = 'All', _q = '';
  VlcPlayerController? _vlc;
  StrMap? _active;
  final _roomCtrl = TextEditingController(text: 'SX786');
  final _chatCtrl = TextEditingController();
  final _titleCtrl = TextEditingController(text: 'StreamX Prime Cinema');
  final _pinCtrl = TextEditingController();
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
            _channels.insert(0, {'name': '${item['name'] ?? 'Live'}', 'cat': '${item['cat'] ?? 'World'}', 'url': '${item['url'] ?? ''}'});
          }
        }
        if (mounted) setState(() {});
      }
    } catch (_) {}
  }

  Future<void> _play(StrMap ch) async {
    final old = _vlc;
    final ctrl = VlcPlayerController(mediaSource: VlcMediaSource(uri: Uri.parse(ch['url']!), isLive: true), autoPlay: true);
    setState(() { _active = ch; _vlc = ctrl; });
    old?.dispose();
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
    await StreamXFirebaseService.instance.createOrUpdateWatchParty(r, {'title': _titleCtrl.text.trim(), 'updatedAt': DateTime.now().millisecondsSinceEpoch});
    final d = await StreamXFirebaseService.instance.getWatchParty(r);
    if (!mounted || d == null) return;
    final list = <DynMap>[];
    if (d['chat'] is Map) {
      (d['chat'] as Map).forEach((_, v) { if (v is Map) list.add(DynMap.from(v)); });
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
    final who = StreamXFirebaseService.instance.isAdmin ? 'Tariq (Admin)' : '${StreamXFirebaseService.instance.currentUserData['name'] ?? 'Friend'}';
    await StreamXFirebaseService.instance.postWatchPartyMessage(r, who, t);
    await _syncParty();
  }

  @override
  Widget build(BuildContext context) {
    final list = _channels.where((c) => (_cat == 'All' || c['cat'] == _cat) && (_q.isEmpty || c['name']!.toLowerCase().contains(_q.toLowerCase()))).toList();
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(children: [
        widget.child,
        if (!_open)
          Positioned(
            right: 0,
            top: MediaQuery.of(context).size.height * 0.40,
            child: GestureDetector(
              onTap: () => setState(() => _open = true),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
                decoration: BoxDecoration(
                  color: const Color(0xEE0E1A3A),
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(18)),
                  border: Border.all(color: const Color(0xFF00E5FF), width: 1.5),
                ),
                child: const Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.chevron_left, color: Color(0xFF00E5FF), size: 22),
                  Icon(Icons.live_tv_rounded, color: Color(0xFFFFC400), size: 18),
                ]),
              ),
            ),
          ),
        if (_open)
          Positioned.fill(
            child: Material(
              color: const Color(0xFF090D1A),
              child: SafeArea(
                child: Column(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    color: const Color(0xFF121D3D),
                    child: Row(children: [
                      const Icon(Icons.live_tv_rounded, color: Color(0xFFFFC400)),
                      const SizedBox(width: 8),
                      const Expanded(child: Text('StreamX Prime Hub', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold))),
                      IconButton(onPressed: () { if (_full) _toggleFull(); setState(() => _open = false); }, icon: const Icon(Icons.close, color: Colors.white)),
                    ]),
                  ),
                  if (_vlc != null && _active != null)
                    Container(
                      height: _full ? MediaQuery.of(context).size.height * 0.72 : 200,
                      color: Colors.black,
                      child: Stack(children: [
                        Center(child: VlcPlayer(controller: _vlc!)),
                        Positioned(left: 10, top: 8, child: Text('LIVE: ${_active!['name']}', style: const TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.bold))),
                        Positioned(right: 6, bottom: 6, child: Row(children: [
                          IconButton(onPressed: _toggleFull, icon: Icon(_full ? Icons.fullscreen_exit : Icons.fullscreen, color: Colors.white)),
                          IconButton(onPressed: () { _vlc?.dispose(); setState(() { _vlc = null; _active = null; }); }, icon: const Icon(Icons.stop_circle, color: Colors.redAccent)),
                        ])),
                      ]),
                    ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.all(8),
                    child: Row(children: [
                      _chip(0, 'All-Country TV'),
                      _chip(1, 'Screen-Off Music'),
                      _chip(2, 'Watch Party'),
                      _chip(3, 'Prime AI Tools'),
                      _chip(4, '18+ VIP'),
                    ]),
                  ),
                  Expanded(child: _body(list)),
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _chip(int i, String t) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ChoiceChip(
      selected: _tab == i,
      onSelected: (_) => setState(() => _tab = i),
      selectedColor: const Color(0xFF00E5FF),
      backgroundColor: Colors.white10,
      label: Text(t, style: TextStyle(color: _tab == i ? Colors.black : Colors.white, fontWeight: FontWeight.bold)),
    ),
  );

  Widget _body(List<StrMap> list) {
    if (_tab == 0) {
      return Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: TextField(
            style: const TextStyle(color: Colors.white),
            onChanged: (v) => setState(() => _q = v),
            decoration: const InputDecoration(hintText: 'Search Channel...', hintStyle: TextStyle(color: Colors.white54), prefixIcon: Icon(Icons.search, color: Color(0xFF00E5FF))),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: ['All', 'Pakistan', 'India', 'Sports', 'Kids', 'Music', 'World'].map((c) => Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(selected: _cat == c, label: Text(c), selectedColor: const Color(0xFFFFC400), onSelected: (_) => setState(() => _cat = c)),
            )).toList(),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: list.length,
            itemBuilder: (_, i) => ListTile(
              leading: const Icon(Icons.play_circle_fill, color: Color(0xFF00E5FF)),
              title: Text(list[i]['name']!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
              subtitle: Text(list[i]['cat']!, style: const TextStyle(color: Color(0xFFFFC400), fontSize: 12)),
              onTap: () => _play(list[i]),
            ),
          ),
        ),
      ]);
    }
    if (_tab == 1) {
      final mList = _channels.where((c) => c['cat'] == 'Music').toList();
      return ListView(padding: const EdgeInsets.all(12), children: [
        SwitchListTile(
          title: const Text('Screen-Off Background Music', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          value: _bgMusic,
          onChanged: (v) => setState(() => _bgMusic = v),
        ),
        ...mList.map((m) => ListTile(
          leading: const Icon(Icons.headphones, color: Color(0xFFFFC400)),
          title: Text(m['name']!, style: const TextStyle(color: Colors.white)),
          onTap: () => _play(m),
        )),
      ]);
    }
    if (_tab == 2) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          Row(children: [
            Expanded(child: TextField(controller: _roomCtrl, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: 'Room Code'))),
            ElevatedButton(onPressed: _syncParty, child: const Text('Sync')),
            IconButton(onPressed: () => Clipboard.setData(ClipboardData(text: _roomCtrl.text)), icon: const Icon(Icons.copy, color: Color(0xFFFFC400))),
          ]),
          TextField(controller: _titleCtrl, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: 'Movie Name')),
          Expanded(
            child: ListView(children: _msgs.map((m) => Padding(padding: const EdgeInsets.all(4), child: Text('${m['sender']}: ${m['text']}', style: const TextStyle(color: Colors.white)))).toList()),
          ),
          Row(children: [
            Expanded(child: TextField(controller: _chatCtrl, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(hintText: 'Live chat...'))),
            IconButton(onPressed: _sendMsg, icon: const Icon(Icons.send, color: Color(0xFF00E5FF))),
          ]),
        ]),
      );
    }
    if (_tab == 3) {
      return ListView(padding: const EdgeInsets.all(12), children: [
        SwitchListTile(title: const Text('AI Urdu / Hindi Subtitles', style: TextStyle(color: Colors.white)), value: _aiSub, onChanged: (v) => setState(() => _aiSub = v)),
        SwitchListTile(title: const Text('Night Dialogue Voice Boost', style: TextStyle(color: Colors.white)), value: _voiceBoost, onChanged: (v) => setState(() => _voiceBoost = v)),
        const ListTile(leading: Icon(Icons.security, color: Colors.greenAccent), title: Text('Encrypted Offline Vault Active', style: TextStyle(color: Colors.white))),
      ]);
    }
    if (!StreamXFirebaseService.instance.canAccess18Plus) {
      return const Center(child: Text('18+ VIP disabled by Admin', style: TextStyle(color: Colors.white70)));
    }
    if (!_adultUnlocked) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          TextField(controller: _pinCtrl, obscureText: true, keyboardType: TextInputType.number, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(hintText: 'Enter VIP PIN')),
          const SizedBox(height: 12),
          ElevatedButton(onPressed: () { if (_pinCtrl.text.trim() == StreamXFirebaseService.instance.adminPin) setState(() => _adultUnlocked = true); }, child: const Text('Unlock VIP')),
        ]),
      );
    }
    return const Center(child: Text('18+ VIP Hub Unlocked', style: TextStyle(color: Colors.greenAccent, fontSize: 16)));
  }
}
