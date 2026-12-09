import 'streamx_firebase_service.dart';
// ignore_for_file: deprecated_member_use, use_build_context_synchronously, unused_import
import 'package:dio/dio.dart';

class StreamXAtoZRepos {
  static const String firebaseUrl = 'https://streamx-prime-default-rtdb.firebaseio.com';

  // 1. SkyStream A-to-Z Repositories
  static const List<String> defaultSkyStreamRepos = [
    'https://raw.githubusercontent.com/recloudstream/cs-repos/master/repos.json',
    'https://raw.githubusercontent.com/SaurabhKaperwan/CSX/builds/repo.json',
    'https://raw.githubusercontent.com/phisher98/cloudstream-extensions-phisher/builds/repo.json',
    'https://raw.githubusercontent.com/codeiva4u/Utils-repo/builds/repo.json',
    'https://raw.githubusercontent.com/LikDev-256/likdev256-tamil-providers/master/repo.json',
    'https://raw.githubusercontent.com/Rowdy-Avocado/Rowdycado-Extensions/builds/repo.json',
  ];

  // 2. CloudStream A-to-Z Repositories (Movies, Hindi/Urdu, Dramas, Sports, Anime + 18+)
  static const List> defaultCloudStreamRepos = [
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
      'name': 'Cs-GizliKeyif 18+ VIP',
      'url': 'https://raw.githubusercontent.com/kraptor123/Cs-GizliKeyif/builds/repo.json',
      'is18Plus': 'true',
    },
  ];

  // 3. Stremio A-to-Z Add-ons (Catalogs, Direct HTTP Streams, Subtitles)
  static const List<String> defaultStremioAddons = [
    'https://v3-cinemeta.strem.io/manifest.json',
    'https://opensubtitles-v3.strem.io/manifest.json',
    'https://mediafusion.elfhosted.com/manifest.json',
    'https://comet.elfhosted.com/manifest.json',
    'https://torrentio.strem.fun/manifest.json',
  ];

  static const List<String> adultStremioAddons = [
    'https://dirty-pink.ers.pw/manifest.json',
  ];

  // 4. Nuvio A-to-Z Scraper Repositories
  static const List<String> defaultNuvioRepos = [
    'https://raw.githubusercontent.com/tapframe/nuvio-providers/main/manifest.json',
  ];

  static Future<List>> getAllCloudStreamRepos({bool include18 = true}) async {
    final list = >[];
    for (final repo in defaultCloudStreamRepos) {
      if (repo['is18Plus'] == 'true' && !include18) continue;
      list.add(repo);
    }
    try {
      final res = await Dio().get('$firebaseUrl/repos.json');
      if (res.data is Map) {
        final map = Map<String, dynamic>.from(res.data);
        map.forEach((key, val) {
          if (val is Map) {
            final is18 = val['is18Plus'] == true;
            if (!is18 || include18) {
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
