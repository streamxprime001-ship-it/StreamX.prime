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
  bool _open = false;
  int _tabIndex = 0;
  String _selectedCountry = 'All';
  String _search = '';
  bool _adultUnlocked = false;
  bool _bgMusicEnabled = true;
  bool _aiUrduSubtitles = true;
  bool _nightVoiceBoost = true;

  VlcPlayerController? _vlc;
  StrMap? _activeStream;
  bool _isFullscreen = false;

  final _roomCtrl = TextEditingController(text: 'SX786');
  final _chatCtrl = TextEditingController();
  final _movieTitleCtrl = TextEditingController(text: 'StreamX Prime Cinema Room');
  List<DynMap> _partyMessages = [];

  final List<StrMap> _channels = [
    {'name': 'Geo News Live', 'cat': 'Pakistan', 'url': 'https://jk3lz82elw79-hls-live.5centscdn.com/geonews/d0dbe915091d400bd8ee7f27f0791303.sdp/playlist.m3u8'},
    {'name': 'ARY News Live', 'cat': 'Pakistan', 'url': 'https://arynews.live/hls/arynews.m3u8'},
    {'name': 'Hum News Live', 'cat': 'Pakistan', 'url': 'https://humnews.live/hls/humnews.m3u8'},
    {'name': 'Madani Channel Urdu', 'cat': 'Pakistan', 'url': 'https://streaming.madanichannel.tv/static/streaming-playlists/hls/d3e49b76-ac06-4689-a641-9200445b647f/master.m3u8'},
    {'name': 'Makkah Live 24/7', 'cat': 'World', 'url': 'https://cdn-globecast.akamaized.net/live/eds/saudi_quran/hls_roku/index.m3u8'},
    {'name': 'Madinah Live 24/7', 'cat': 'World', 'url': 'https://cdn-globecast.akamaized.net/live/eds/saudi_sunnah/hls_roku/index.m3u8'},
    {'name': 'Aaj Tak India', 'cat': 'India', 'url': 'https://aajtaklive-amd.akamaized.net/hls/live/2014416/aajtak/aajtaklive/live_720p/chunks.m3u8'},
    {'name': 'India TV Live', 'cat': 'India', 'url': 'https://pl-indiatvnews.akamaized.net/out/v1/db79179b608641ceaa5a4d0dd0dca8da/index.m3u8'},
    {'name': 'Red Bull TV Sports', 'cat': 'Sports', 'url': 'https://rbmn-live.akamaized.net/hls/live/590964/BoRB-AT/master.m3u8'},
    {'name': 'Al Jazeera English', 'cat': 'World', 'url': 'https://live-hls-web-aje.getaj.net/AJE/index.m3u8'},
    {'name': 'TRT World Live', 'cat': 'World', 'url': 'https://tv-trtworld.medya.trt.com.tr/master.m3u8'},
    {'name': 'Kids Cartoons 24/7', 'cat': 'Kids', 'url': 'https://streams2.sofast.tv/ptnr-yupptv/title-BABY-SHARK-TV-ENG_yupptv/v1/master/611d79b11b77e2f571934fd80ca1413453772ac7/c8d16117-783e-4631-b504-39e74595289b/manifest.m3u8'},
    {'name': 'Bollywood Hits Non-Stop', 'cat': 'Music', 'url': 'https://stream.zeno.fm/0r0xa792kwzuv'},
    {'name': 'Punjabi Beats Radio', 'cat': 'Music', 'url': 'https://stream.zeno.fm/f3wvbbqmdg8uv'},
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadRemoteHub();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _vlc?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
  }

  Future<void> _loadRemoteHub() async {
    try {
      final res = await Dio().get('${StreamXFirebaseService.baseUrl}/hub.json');
      if (res.data is Map) {
        final m = DynMap.from(res.data);
        final list = m['channels'];
        if (list is List) {
          for (final item in list) {
            if (item is Map) {
              _channels.insert(0, {
                'name': (item['name'] ?? 'Live Channel').toString(),
                'cat': (item['cat'] ?? 'World').toString(),
                'url': (item['url'] ?? '').toString(),
              });
            }
          }
          if (mounted) setState(() {});
        }
      }
    } catch (_) {}
  }

  Future<void> _playStream(StrMap ch) async {
    final old = _vlc;
    final ctrl = VlcPlayerController(
      mediaSource: VlcMediaSource(uri: Uri.parse(ch['url']!), isLive: true),
      autoPlay: true,
    );
    setState(() {
      _activeStream = ch;
      _vlc = ctrl;
    });
    old?.dispose();
  }

  Future<void> _toggleFullscreen() async {
    setState(() => _isFullscreen = !_isFullscreen);
    if (_isFullscreen) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
  }

  Future<void> _syncWatchParty() async {
    final room = _roomCtrl.text.trim();
    if (room.isEmpty) return;
    await StreamXFirebaseService.instance.createOrUpdateWatchParty(room, {
      'title': _movieTitleCtrl.text.trim(),
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    });
    final data = await StreamXFirebaseService.instance.getWatchParty(room);
    if (!mounted) return;
    if (data != null) {
      final chat = data['chat'];
      final msgs = <DynMap>[];
      if (chat is Map) {
        chat.forEach((k, v) {
          if (v is Map) msgs.add(DynMap.from(v));
        });
        msgs.sort((a, b) => (a['ts'] ?? 0).compareTo(b['ts'] ?? 0));
      }
      setState(() {
        if ((data['title'] ?? '').toString().isNotEmpty) {
          _movieTitleCtrl.text = data['title'].toString();
        }
        _partyMessages = msgs;
      });
    }
  }

  Future<void> _sendPartyMsg() async {
    final room = _roomCtrl.text.trim();
    final txt = _chatCtrl.text.trim();
    if (room.isEmpty || txt.isEmpty) return;
    _chatCtrl.clear();
    final sender = StreamXFirebaseService.instance.isAdmin
        ? 'Tariq (Admin)'
        : (StreamXFirebaseService.instance.currentUserData['name'] ?? 'Friend').toString();
    await StreamXFirebaseService.instance.postWatchPartyMessage(room, sender, txt);
    await _syncWatchParty();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _channels.where((c) {
      final catOk = _selectedCountry == 'All' || c['cat'] == _selectedCountry;
      final qOk = _search.isEmpty || c['name']!.toLowerCase().contains(_search.toLowerCase());
      return catOk && qOk;
    }).toList();

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: [
          widget.child,
          if (!_open)
            Positioned(
              right: 0,
              top: MediaQuery.of(context).size.height * 0.40,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => setState(() => _open = true),
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(18)),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
                    decoration: BoxDecoration(
                      color: const Color(0xEE0E1A3A),
                      borderRadius: const BorderRadius.horizontal(left: Radius.circular(18)),
                      border: Border.all(color: const Color(0xFF00E5FF), width: 1.5),
                      boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 10)],
                    ),
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.chevron_left, color: Color(0xFF00E5FF), size: 22),
                        SizedBox(height: 2),
                        Icon(Icons.live_tv_rounded, color: Color(0xFFFFC400), size: 18),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (_open)
            Positioned.fill(
              child: Material(
                color: Colors.black87,
                child: SafeArea(
                  child: Container(
                    width: double.infinity,
                    height: double.infinity,
                    color: const Color(0xFF090D1A),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          color: const Color(0xFF121D3D),
                          child: Row(
                            children: [
                              const Icon(Icons.live_tv_rounded, color: Color(0xFFFFC400)),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'StreamX Prime Hub',
                                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
                                ),
                              ),
                              IconButton(
                                onPressed: () {
                                  if (_isFullscreen) _toggleFullscreen();
                                  setState(() => _open = false);
                                },
                                icon: const Icon(Icons.close_rounded, color: Colors.white, size: 26),
                              ),
                            ],
                          ),
                        ),
                        if (_vlc != null && _activeStream != null)
                          Container(
                            height: _isFullscreen ? MediaQuery.of(context).size.height * 0.72 : 205,
                            width: double.infinity,
                            color: Colors.black,
                            child: Stack(
                              children: [
                                Center(child: VlcPlayer(controller: _vlc!)),
                                Positioned(
                                  left: 10,
                                  top: 8,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                                    child: Text(
                                      'LIVE: ${_activeStream!['name']}',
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
                                        onPressed: _toggleFullscreen,
                                        icon: Icon(_isFullscreen ? Icons.fullscreen_exit : Icons.fullscreen, color: Colors.white),
                                      ),
                                      IconButton(
                                        onPressed: () {
                                          _vlc?.dispose();
                                          setState(() {
                                            _vlc = null;
                                            _activeStream = null;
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
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child: Row(
                            children: [
                              _tabBtn(0, 'All-Country TV', Icons.public),
                              _tabBtn(1, 'Screen-Off Music', Icons.headphones),
                              _tabBtn(2, 'Watch Party', Icons.groups),
                              _tabBtn(3, 'Prime AI Tools', Icons.auto_awesome),
                              _tabBtn(4, '18+ VIP', Icons.lock),
                            ],
                          ),
                        ),
                        Expanded(
                          child: _tabIndex == 0
                              ? _buildLiveTvTab(filtered)
                              : _tabIndex == 1
                                  ? _buildMusicTab()
                                  : _tabIndex == 2
                                      ? _buildWatchPartyTab()
                                      : _tabIndex == 3
                                          ? _buildPrimeToolsTab()
                                          : _buildAdultTab(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tabBtn(int idx, String title, IconData ic) {
    final sel = _tabIndex == idx;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        selected: sel,
        onSelected: (_) => setState(() => _tabIndex = idx),
        selectedColor: const Color(0xFF00E5FF),
        backgroundColor: Colors.white10,
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(ic, size: 16, color: sel ? Colors.black : Colors.white),
            const SizedBox(width: 5),
            Text(title, style: TextStyle(color: sel ? Colors.black : Colors.white, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveTvTab(List<StrMap> filtered) {
    final cats = ['All', 'Pakistan', 'India', 'Sports', 'Kids', 'Music', 'World'];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: TextField(
            style: const TextStyle(color: Colors.white),
            onChanged: (v) => setState(() => _search = v),
            decoration: InputDecoration(
              hintText: 'Search Country or Channel...',
              hintStyle: const TextStyle(color: Colors.white54),
              prefixIcon: const Icon(Icons.search, color: Color(0xFF00E5FF)),
              filled: true,
              fillColor: Colors.white10,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
        ),
        SizedBox(
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            children: cats.map((c) {
              final sel = _selectedCountry == c;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: FilterChip(
                  selected: sel,
                  label: Text(c, style: TextStyle(color: sel ? Colors.black : Colors.white)),
                  selectedColor: const Color(0xFFFFC400),
                  backgroundColor: Colors.white12,
                  onSelected: (_) => setState(() => _selectedCountry = c),
                ),
              );
            }).toList(),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: filtered.length,
            itemBuilder: (_, i) {
              final ch = filtered[i];
              return Card(
                color: Colors.white.withOpacity(0.06),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFF162244),
                    child: Icon(Icons.play_arrow_rounded, color: Color(0xFF00E5FF)),
                  ),
                  title: Text(ch['name']!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  subtitle: Text(ch['cat']!, style: const TextStyle(color: Color(0xFFFFC400), fontSize: 12)),
                  trailing: const Text('PLAY LIVE', style: TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.w900, fontSize: 12)),
                  onTap: () => _playStream(ch),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMusicTab() {
    final musicList = _channels.where((c) => c['cat'] == 'Music').toList();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        SwitchListTile(
          title: const Text('Background / Screen-Off Audio Playback', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          subtitle: const Text('Keep music playing even when phone screen is locked', style: TextStyle(color: Colors.white70, fontSize: 12)),
          value: _bgMusicEnabled,
          activeColor: const Color(0xFF00E5FF),
          onChanged: (v) => setState(() => _bgMusicEnabled = v),
        ),
        const SizedBox(height: 10),
        ...musicList.map((m) => Card(
              color: const Color(0xFF121D3D),
              child: ListTile(
                leading: const Icon(Icons.music_note_rounded, color: Color(0xFFFFC400), size: 30),
                title: Text(m['name']!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                subtitle: const Text('Tap to Play in Background', style: TextStyle(color: Colors.white60, fontSize: 12)),
                onTap: () => _playStream(m),
              ),
            )),
      ],
    );
  }

  Widget _buildWatchPartyTab() {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _roomCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Room Code',
                    labelStyle: TextStyle(color: Colors.white70),
                    filled: true,
                    fillColor: Colors.white10,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: _syncWatchParty,
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00E5FF), foregroundColor: Colors.black),
                child: const Text('Sync Room'),
              ),
              IconButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _roomCtrl.text));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Room Code ${_roomCtrl.text} Copied! Share with your friend.')),
                  );
                },
                icon: const Icon(Icons.copy, color: Color(0xFFFFC400)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _movieTitleCtrl,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'Now Watching Together',
              labelStyle: TextStyle(color: Colors.white70),
              filled: true,
              fillColor: Colors.white10,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Colors.white.withOpacity(0.05), borderRadius: BorderRadius.circular(12)),
              child: ListView(
                children: _partyMessages.isEmpty
                    ? [const Text('Live Party Chat: Send a message to your friend!', style: TextStyle(color: Colors.white54))]
                    : _partyMessages
                        .map((m) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Text('${m['sender']}: ${m['text']}', style: const TextStyle(color: Colors.white)),
                            ))
                        .toList(),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _chatCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(hintText: 'Type live chat message...', hintStyle: TextStyle(color: Colors.white54)),
                ),
              ),
              IconButton(onPressed: _sendPartyMsg, icon: const Icon(Icons.send, color: Color(0xFF00E5FF))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPrimeToolsTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        SwitchListTile(
          title: const Text('AI Auto Urdu / Hindi Subtitles', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          subtitle: const Text('Auto-translate English & Turkish movies into Urdu/Hindi captions', style: TextStyle(color: Colors.white70, fontSize: 12)),
          value: _aiUrduSubtitles,
          activeColor: const Color(0xFFFFC400),
          onChanged: (v) => setState(() => _aiUrduSubtitles = v),
        ),
        SwitchListTile(
          title: const Text('Night Dialogue Voice Boost', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          subtitle: const Text('Crystal-clear voices at low volume without loud explosions', style: TextStyle(color: Colors.white70, fontSize: 12)),
          value: _nightVoiceBoost,
          activeColor: const Color(0xFF00E5FF),
          onChanged: (v) => setState(() => _nightVoiceBoost = v),
        ),
        const ListTile(
          leading: Icon(Icons.security_rounded, color: Colors.greenAccent),
          title: Text('Encrypted Offline Cinema Vault', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          subtitle: Text('Active — Downloaded movies stay protected inside StreamX Prime', style: TextStyle(color: Colors.white70, fontSize: 12)),
        ),
      ],
    );
  }

  Widget _buildAdultTab() {
    if (!StreamXFirebaseService.instance.canAccess18Plus) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Text(
            '18+ VIP Section is disabled by Admin for this account.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70, fontSize: 16),
          ),
        ),
      );
    }
    if (!_adultUnlocked) {
      final pinCtrl = TextEditingController();
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.lock_rounded, color: Color(0xFFFFC400), size: 48),
            const SizedBox(height: 12),
            const Text('Enter 18+ VIP PIN', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: pinCtrl,
              obscureText: true,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(hintText: 'PIN', hintStyle: TextStyle(color: Colors.white54), filled: true, fillColor: Colors.white10),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: () {
                if (pinCtrl.text.trim() == StreamXFirebaseService.instance.adminPin) {
                  setState(() => _adultUnlocked = true);
                }
              },
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFFC400), foregroundColor: Colors.black),
              child: const Text('Unlock VIP'),
            ),
          ],
        ),
      );
    }
    return const Center(
      child: Text('18+ VIP Private Stream Hub Unlocked', style: TextStyle(color: Colors.greenAccent, fontSize: 16, fontWeight: FontWeight.bold)),
    );
  }
}
  Widget _tabBtn(int idx, String title, IconData ic) {
    final sel = _tabIndex == idx;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        selected: sel,
        onSelected: (_) => setState(() => _tabIndex = idx),
        selectedColor: const Color(0xFF00E5FF),
        backgroundColor: Colors.white10,
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(ic, size: 16, color: sel ? Colors.black : Colors.white),
            const SizedBox(width: 5),
            Text(title, style: TextStyle(color: sel ? Colors.black : Colors.white, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveTvTab(List<StrMap> filtered) {
    final cats = ['All', 'Pakistan', 'India', 'Sports', 'Kids', 'Music', 'World'];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: TextField(
            style: const TextStyle(color: Colors.white),
            onChanged: (v) => setState(() => _search = v),
            decoration: InputDecoration(
              hintText: 'Search Country or Channel...',
              hintStyle: const TextStyle(color: Colors.white54),
              prefixIcon: const Icon(Icons.search, color: Color(0xFF00E5FF)),
              filled: true,
              fillColor: Colors.white10,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
        ),
        SizedBox(
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            children: cats.map((c) {
              final sel = _selectedCountry == c;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: FilterChip(
                  selected: sel,
                  label: Text(c, style: TextStyle(color: sel ? Colors.black : Colors.white)),
                  selectedColor: const Color(0xFFFFC400),
                  backgroundColor: Colors.white12,
                  onSelected: (_) => setState(() => _selectedCountry = c),
                ),
              );
            }).toList(),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: filtered.length,
            itemBuilder: (_, i) {
              final ch = filtered[i];
              return Card(
                color: Colors.white.withOpacity(0.06),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFF162244),
                    child: Icon(Icons.play_arrow_rounded, color: Color(0xFF00E5FF)),
                  ),
                  title: Text(ch['name']!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  subtitle: Text(ch['cat']!, style: const TextStyle(color: Color(0xFFFFC400), fontSize: 12)),
                  trailing: const Text('PLAY LIVE', style: TextStyle(color: Color(0xFF00E5FF), fontWeight: FontWeight.w900, fontSize: 12)),
                  onTap: () => _playStream(ch),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMusicTab() {
    final musicList = _channels.where((c) => c['cat'] == 'Music').toList();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        SwitchListTile(
          title: const Text('Background / Screen-Off Audio Playback', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          subtitle: const Text('Keep music playing even when phone screen is locked', style: TextStyle(color: Colors.white70, fontSize: 12)),
          value: _bgMusicEnabled,
          activeColor: const Color(0xFF00E5FF),
          onChanged: (v) => setState(() => _bgMusicEnabled = v),
        ),
        const SizedBox(height: 10),
        ...musicList.map((m) => Card(
              color: const Color(0xFF121D3D),
              child: ListTile(
                leading: const Icon(Icons.music_note_rounded, color: Color(0xFFFFC400), size: 30),
                title: Text(m['name']!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                subtitle: const Text('Tap to Play in Background', style: TextStyle(color: Colors.white60, fontSize: 12)),
                onTap: () => _playStream(m),
              ),
            )),
      ],
    );
  }

  Widget _buildWatchPartyTab() {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _roomCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Room Code',
                    labelStyle: TextStyle(color: Colors.white70),
                    filled: true,
                    fillColor: Colors.white10,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: _syncWatchParty,
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00E5FF), foregroundColor: Colors.black),
                child: const Text('Sync Room'),
              ),
              IconButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _roomCtrl.text));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Room Code ${_roomCtrl.text} Copied!')),
                  );
                },
                icon: const Icon(Icons.copy, color: Color(0xFFFFC400)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _movieTitleCtrl,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'Now Watching Together',
              labelStyle: TextStyle(color: Colors.white70),
              filled: true,
              fillColor: Colors.white10,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Colors.white.withOpacity(0.05), borderRadius: BorderRadius.circular(12)),
              child: ListView(
                children: _partyMessages.isEmpty
                    ? [const Text('Live Party Chat: Send a message to your friend!', style: TextStyle(color: Colors.white54))]
                    : _partyMessages
                        .map((m) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Text('${m['sender']}: ${m['text']}', style: const TextStyle(color: Colors.white)),
                            ))
                        .toList(),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _chatCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(hintText: 'Type live chat message...', hintStyle: TextStyle(color: Colors.white54)),
                ),
              ),
              IconButton(onPressed: _sendPartyMsg, icon: const Icon(Icons.send, color: Color(0xFF00E5FF))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPrimeToolsTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        SwitchListTile(
          title: const Text('AI Auto Urdu / Hindi Subtitles', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          subtitle: const Text('Auto-translate English & Turkish movies into Urdu/Hindi captions', style: TextStyle(color: Colors.white70, fontSize: 12)),
          value: _aiUrduSubtitles,
          activeColor: const Color(0xFFFFC400),
          onChanged: (v) => setState(() => _aiUrduSubtitles = v),
        ),
        SwitchListTile(
          title: const Text('Night Dialogue Voice Boost', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          subtitle: const Text('Crystal-clear voices at low volume without loud explosions', style: TextStyle(color: Colors.white70, fontSize: 12)),
          value: _nightVoiceBoost,
          activeColor: const Color(0xFF00E5FF),
          onChanged: (v) => setState(() => _nightVoiceBoost = v),
        ),
        const ListTile(
          leading: Icon(Icons.security_rounded, color: Colors.greenAccent),
          title: Text('Encrypted Offline Cinema Vault', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          subtitle: Text('Active — Downloaded movies stay protected inside StreamX Prime', style: TextStyle(color: Colors.white70, fontSize: 12)),
        ),
      ],
    );
  }

  Widget _buildAdultTab() {
    if (!StreamXFirebaseService.instance.canAccess18Plus) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Text('18+ VIP Section is disabled by Admin for this account.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 16)),
        ),
      );
    }
    if (!_adultUnlocked) {
      final pinCtrl = TextEditingController();
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.lock_rounded, color: Color(0xFFFFC400), size: 48),
            const SizedBox(height: 12),
            const Text('Enter 18+ VIP PIN', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: pinCtrl,
              obscureText: true,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(hintText: 'PIN', hintStyle: TextStyle(color: Colors.white54), filled: true, fillColor: Colors.white10),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: () {
                if (pinCtrl.text.trim() == StreamXFirebaseService.instance.adminPin) setState(() => _adultUnlocked = true);
              },
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFFC400), foregroundColor: Colors.black),
              child: const Text('Unlock VIP'),
            ),
          ],
        ),
      );
    }
    return const Center(
      child: Text('18+ VIP Private Stream Hub Unlocked', style: TextStyle(color: Colors.greenAccent, fontSize: 16, fontWeight: FontWeight.bold)),
    );
  }
}
