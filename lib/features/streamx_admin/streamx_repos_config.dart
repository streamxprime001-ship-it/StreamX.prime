// ignore_for_file: deprecated_member_use, unused_import
import 'package:dio/dio.dart';

class StreamXAtoZRepos {
  StreamXAtoZRepos._();

  static const String firebaseUrl = 'https://streamx-prime-default-rtdb.firebaseio.com';

  static const List<String> defaultSkyStreamRepos = [
    'https://raw.githubusercontent.com/recloudstream/cs-repos/master/repos.json',
    'https://raw.githubusercontent.com/SaurabhKaperwan/CSX/builds/repo.json',
    'https://raw.githubusercontent.com/phisher98/cloudstream-extensions-phisher/builds/repo.json',
    'https://raw.githubusercontent.com/codeiva4u/Utils-repo/builds/repo.json',
    'https://raw.githubusercontent.com/LikDev-256/likdev256-tamil-providers/master/repo.json',
    'https://raw.githubusercontent.com/Rowdy-Avocado/Rowdycado-Extensions/builds/repo.json',
  ];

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
      'url': 'https://raw.githubusercontent.com/LikDev-256/likdev256-tamil-providers/master/repo.json',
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

  static const List<String> defaultNuvioRepos = [
    'https://raw.githubusercontent.com/tapframe/nuvio-providers/main/manifest.json',
  ];

  static Future<List<Map<String, String>>> getAllCloudStreamRepos({bool include18 = true}) async {
    final List<Map<String, String>> result = [];
    for (final repo in defaultCloudStreamRepos) {
      if (repo['is18Plus'] == 'true' && !include18) {
        continue;
      }
      result.add(Map<String, String>.from(repo));
    }
    try {
      final response = await Dio().get('$firebaseUrl/repos.json');
      if (response.data is Map) {
        final Map<dynamic, dynamic> rawMap = response.data as Map<dynamic, dynamic>;
        rawMap.forEach((key, value) {
          if (value is Map) {
            final bool is18 = value['is18Plus'] == true;
            if (!is18 || include18) {
              result.add({
                'name': (value['name'] ?? key).toString(),
                'url': (value['url'] ?? '').toString(),
                'is18Plus': is18.toString(),
              });
            }
          }
        });
      }
    } catch (_) {}
    return result.where((item) => (item['url'] ?? '').startsWith('http')).toList();
  }

  static Future<List>> getAllowedCloudStreamRepos({bool include18 = true}) async {
    final List> result = [];
    for (final repo in defaultCloudStreamRepos) {
      if (repo['is18Plus'] == 'true' && !include18) {
        continue;
      }
      result.add(Map<String, String>.from(repo));
    }
    return result;
  }
}
