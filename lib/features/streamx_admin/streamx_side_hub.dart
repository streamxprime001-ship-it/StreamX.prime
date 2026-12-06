import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vlc_player/vlc_player.dart';
import 'streamx_auth_wrapper.dart';
import 'streamx_firebase_service.dart';

class StreamXSideHubOverlay extends StatelessWidget {
  final Widget child;
  const StreamXSideHubOverlay({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final isAdmin = StreamXFirebaseService.instance.isAdmin;
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        child,
        // Right-edge Side Arrow Handle
        Positioned(
          right: 0,
          top: MediaQuery.of(context).size.height * 0.42,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (isAdmin)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: const Color(0xFFFFC300),
                    borderRadius: const BorderRadius.horizontal(left: Radius.circular(14)),
                    elevation: 6,
                    child: InkWell(
                      borderRadius: const BorderRadius.horizontal(left: Radius.circular(14)),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const StreamXAdminPanel()),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        child: Icon(Icons.admin_panel_settings, color: Colors.black, size: 20),
                      ),
                    ),
                  ),
                ),
              Material(
                color: const Color(0xFF121829).withOpacity(0.92),
                borderRadius: const BorderRadius.horizontal(left: Radius.circular(18)),
                elevation: 8,
                child: InkWell(
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(18)),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const StreamXHubScreen()),
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
                    decoration: BoxDecoration(
                      borderRadius: const BorderRadius.horizontal(left: Radius.circular(18)),
                      border: Border.all(color: const Color(0xFF00D2FF).withOpacity(0.6)),
                    ),
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.arrow_back_ios_new_rounded, color: Color(0xFF00D2FF), size: 18),
                        SizedBox(height: 4),
                        Icon(Icons.live_tv_rounded, color: Colors.white, size: 16),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class StreamXHubScreen extends StatefulWidget {
  const StreamXHubScreen({super.key});

  @override
  State<StreamXHubScreen> createState() => _StreamXHubScreenState();
}

class _StreamXHubScreenState extends State<StreamXHubScreen> {
  static const String _firebaseUrl = 'https://streamx-prime-default-rtdb.firebaseio.com';
  int _selectedCategory = 0; // 0: Live TV, 1: Cartoons, 2: Music & Qawwali, 3: 18+ (Hidden)
  bool _isFullscreen = false;
  bool _adultPinVerified = false;
  VlcPlayerController? _vlc;
  Map<String, String>? _activeChannel;

  final Map<String, List>> _channels = {
    'livetv': [
      {'name': 'Geo News Live', 'cat': 'Pakistan News', 'url': 'https://jk3lz82elw79-hls-live.5centscdn.com/geonews/d0dbe915091d400bd8ee7f27f0791303.sdp/playlist.m3u8'},
      {'name': 'ARY News Live', 'cat': 'Pakistan News', 'url': 'https://arynews.tv/live/arynews.m3u8'},
      {'name': 'Hum News Live', 'cat': 'Pakistan News', 'url': 'https://humnews.pk/live/humnews.m3u8'},
      {'name': 'Madani Channel Live', 'cat': 'Islamic', 'url': 'https://streaming.madanichannel.tv/static/streaming-screens-madani-channel/index.m3u8'},
      {'name': 'Al Jazeera English', 'cat': 'World News', 'url': 'https://live-hls-web-aje.getaj.net/AJE/index.m3u8'},
      {'name': 'Red Bull Sports TV', 'cat': 'Live Sports', 'url': 'https://rbmn-live.akamaized.net/hls/live/590964/BoRB-AT/master.m3u8'},
    ],
    'cartoons': [
      {'name': 'Kids Cartoons 24/7 (Hindi/Urdu)', 'cat': 'Kids TV', 'url': 'https://amg01448-amg01448c16-rakuten-uk-2986.playouts.now.amagi.tv/playlist/amg01448-amg01448c16-rakuten-uk/playlist.m3u8'},
      {'name': 'Moonbug Kids & CoComelon', 'cat': 'Nursery Rhymes', 'url': 'https://moonbug-rokuus.amagi.tv/playlist.m3u8'},
      {'name': 'Baby Shark & Kids Songs TV', 'cat': 'Preschool', 'url': 'https://newidco-babysharktv-1-us.roku.wurl.tv/playlist.m3u8'},
      {'name': 'Lego Kids & Action Cartoons', 'cat': 'Adventure', 'url': 'https://lego-channel-us.samsung.wurl.tv/playlist.m3u8'},
      {'name': 'Pocket.watch Kids Shows', 'cat': 'Cartoons', 'url': 'https://pocketwatch-samsungus.amagi.tv/playlist.m3u8'},
    ],
    'music': [
      {'name': 'Sufi Qawwali & Coke Studio Radio', 'cat': 'Qawwali & Sufi', 'url': 'https://stream.zeno.fm/0r0xa792kwzuv'},
      {'name': 'Pakistani & Bollywood Hits 24/7', 'cat': 'Music TV', 'url': 'https://9xjhakaas-plex.amagi.tv/playlist.m3u8'},
      {'name': '9XM Hindi Music Live', 'cat': 'Hindi Music', 'url': 'https://d35j504z0x2vu2.cloudfront.net/v1/master/0bc8e8376bd8417a1b6761138aa41c26c7309312/9xm/master.m3u8'},
      {'name': 'Naat & Tilawat 24/7 Stream', 'cat': 'Naat & Islamic', 'url': 'https://stream.zeno.fm/4d278683938uv'},
    ],
    'adult': [],
  };

  @override
  void initState() {
    super.initState();
    _loadFirebaseHubChannels();
  }

  Future<void> _loadFirebaseHubChannels() async {
    try {
      final res = await Dio().get('$_firebaseUrl/hub.json');
      if (res.data is Map && mounted) {
        final data = Map<String, dynamic>.from(res.data);
        setState(() {
          for (final key in ['livetv', 'cartoons', 'music', 'adult']) {
            if (data[key] is Map) {
              final items = >[];
              (data[key] as Map).forEach((_, v) {
                if (v is Map && (v['url'] ?? '').toString().startsWith('http')) {
                  items.add({
                    'name': (v['name'] ?? 'Channel').toString(),
                    'cat': (v['cat'] ?? key.toUpperCase()).toString(),
                    'url': v['url'].toString(),
                  });
                }
              });
              if (items.isNotEmpty) {
                _channels[key] = [...items, ...?_channels[key]];
              }
            }
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _playChannel(Map<String, String> ch) async {
    final old = _vlc;
    final ctrl = VlcPlayerController(
      mediaSource: VlcMediaSource(uri: Uri.parse(ch['url']!), isLive: true),
      autoPlay: true,
    );
    setState(() {
      _activeChannel = ch;
      _vlc = ctrl;
    });
    await old?.dispose();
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

  Future<void> _openAdultCategory() async {
    if (_adultPinVerified) {
      setState(() => _selectedCategory = 3);
      return;
    }
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF121829),
        title: const Text('18+ PIN Verification'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Enter Admin PIN', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim() == StreamXFirebaseService.instance.adminPin),
            child: const Text('Unlock'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(() {
        _adultPinVerified = true;
        _selectedCategory = 3;
      });
    }
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _vlc?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final show18 = StreamXFirebaseService.instance.canAccess18Plus;
    final keys = ['livetv', 'cartoons', 'music', if (show18) 'adult'];
    final currentKey = keys[_selectedCategory.clamp(0, keys.length - 1)];
    final list = _channels[currentKey] ?? [];

    if (_isFullscreen && _vlc != null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          onTap: _toggleFullscreen,
          child: Stack(
            children: [
              Center(child: VlcPlayer(key: ValueKey(_activeChannel?['url']), controller: _vlc!)),
              Positioned(
                top: 16,
                left: 16,
                child: IconButton(
                  icon: const Icon(Icons.arrow_back, color: Colors.white, size: 28),
                  onPressed: _toggleFullscreen,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0A0E1A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF121829),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Color(0xFF00D2FF)),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('StreamX Prime Hub', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: Column(
        children: [
          if (_vlc != null)
            AspectRatio(
              aspectRatio: 16 / 9,
              child: GestureDetector(
                onTap: _toggleFullscreen,
                child: Stack(
                  children: [
                    Container(
                      color: Colors.black,
                      child: VlcPlayer(key: ValueKey(_activeChannel?['url']), controller: _vlc!),
                    ),
                    Positioned(
                      bottom: 8,
                      left: 12,
                      right: 12,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                            child: Text(_activeChannel?['name'] ?? '', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                          IconButton(
                            icon: const Icon(Icons.fullscreen, color: Colors.white),
                            onPressed: _toggleFullscreen,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                _catChip(0, 'Live TV', Icons.live_tv),
                const SizedBox(width: 8),
                _catChip(1, 'Cartoons & Kids', Icons.child_care),
                const SizedBox(width: 8),
                _catChip(2, 'Music & Qawwali', Icons.music_note),
                if (show18) ...[
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Icons.lock, size: 16, color: Colors.redAccent),
                    label: const Text('18+ VIP'),
                    backgroundColor: _selectedCategory == 3 ? Colors.redAccent.withOpacity(0.3) : const Color(0xFF121829),
                    onPressed: _openAdultCategory,
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('No channels added in this section yet.', style: TextStyle(color: Colors.white60)))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final ch = list[i];
                      final playing = _activeChannel?['url'] == ch['url'];
                      return Card(
                        color: playing ? const Color(0xFF00D2FF).withOpacity(0.18) : const Color(0xFF121829),
                        child: ListTile(
                          leading: Icon(
                            playing ? Icons.equalizer : Icons.play_circle_fill,
                            color: playing ? const Color(0xFFFFC300) : const Color(0xFF00D2FF),
                          ),
                          title: Text(ch['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(ch['cat'] ?? '', style: const TextStyle(color: Colors.white60, fontSize: 12)),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _playChannel(ch),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _catChip(int index, String label, IconData icon) {
    final active = _selectedCategory == index;
    return ChoiceChip(
      avatar: Icon(icon, size: 16, color: active ? Colors.black : const Color(0xFF00D2FF)),
      label: Text(label, style: TextStyle(color: active ? Colors.black : Colors.white, fontWeight: FontWeight.bold)),
      selected: active,
      selectedColor: const Color(0xFF00D2FF),
      backgroundColor: const Color(0xFF121829),
      onSelected: (_) => setState(() => _selectedCategory = index),
    );
  }
}
