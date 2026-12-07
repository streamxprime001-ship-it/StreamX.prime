import 'package:dio/dio.dart';
import 'streamx_firebase_service.dart';

class StreamXAtoZRepos {
  static const String firebaseUrl = 'https://streamx-prime-default-rtdb.firebaseio.com';

  /// 1. A-to-Z CloudStream Repositories (Hindi/Urdu, Movies, Dramas, Live Sports, Anime)
  static const List<Map<String, String>> defaultCloudStreamRepos = [
    {
      'name': 'CSX Mega Repo (Hindi & Global)',
      'url': 'https://raw.githubusercontent.com/SaurabhKaperwan/CSX/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Phisher All-in-One Repo',
      'url': 'https://raw.githubusercontent.com/phisher98/cloudstream-extensions-phisher/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'CNC Verse & Indian Dramas',
      'url': 'https://raw.githubusercontent.com/codeiva4u/Utils-repo/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'LikDev Indian & South Repo',
      'url': 'https://raw.githubusercontent.com/LikDev-256/likdev256-tamil-providers/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Rowdycado Backup Repo',
      'url': 'https://raw.githubusercontent.com/Rowdy-Avocado/Rowdycado-Extensions/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Cs-GizliKeyif +18',
      'url': 'https://raw.githubusercontent.com/kraptor123/Cs-GizliKeyif/builds/repo.json',
      'is18Plus': 'true',
    },
  ];

  /// 2. A-to-Z Stremio Add-ons (Backup Streams, Sports & Subtitles)
  static const List<String> defaultStremioAddons = [
    'https://mediafusion.elfhosted.com/manifest.json',
    'https://torrentio.strem.fun/manifest.json',
    'https://comet.elfhosted.com/manifest.json',
    'https://opensubtitles-v3.strem.io/manifest.json',
  ];

  /// 3. A-to-Z Nuvio Scraper Repositories
  static const List<String> defaultNuvioRepos = [
    'https://raw.githubusercontent.com/tapframe/nuvio-providers/main/manifest.json',
  ];

  static Future<List<Map<String, String>>> getAllowedCloudStreamRepos() async {
    final allow18 = StreamXFirebaseService.instance.canAccess18Plus;
    final list = <Map<String, String>>[];

    for (final repo in defaultCloudStreamRepos) {
      if (repo['is18Plus'] == 'true' && !allow18) continue;
      list.add(repo);
    }

    try {
      final res = await Dio().get('$firebaseUrl/repos.json');
      if (res.data is Map) {
        final map = Map<String, dynamic>.from(res.data);
        map.forEach((key, val) {
          if (val is Map) {
            final is18 = val['is18Plus'] == true;
            if (!is18 || allow18) {
              list.add({
                'name': (val['name'] ?? key).toString(),
                'url': (val['url'] ?? '').toString(),
                'is18Plus': is18.toString(),
              });
            }
          }
        });
      }
    } catch (_) {}

    return list.where((e) => (e['url'] ?? '').startsWith('http')).toList();
  }
}
