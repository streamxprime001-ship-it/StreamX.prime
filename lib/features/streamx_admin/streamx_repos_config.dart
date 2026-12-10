// ignore_for_file: deprecated_member_use, unused_import

typedef RepoMap = Map<String, String>;
typedef RepoList = List<RepoMap>;

class StreamXAtoZRepos {
  StreamXAtoZRepos._();

  static const String firebaseUrl = 'https://streamx-prime-default-rtdb.firebaseio.com';

  static const List<String> defaultSkyStreamRepos = [
    'https://raw.githubusercontent.com/recloudstream/cs-repos/master/repos-db.json',
    'https://raw.githubusercontent.com/SaurabhKaperwan/CSX/builds/repo.json',
    'https://raw.githubusercontent.com/phisher98/cloudstream-extensions-phisher/builds/repo.json',
    'https://raw.githubusercontent.com/hexated/cloudstream-extensions-hexated/builds/repo.json',
    'https://raw.githubusercontent.com/Rowdy-Avocado/Rowdycado-Extensions/builds/repo.json',
    'https://raw.githubusercontent.com/codeiva4u/Utils-repo/builds/repo.json',
    'https://raw.githubusercontent.com/LikDev-256/likdev256-tamil-providers/master/repo.json',
    'https://raw.githubusercontent.com/Stormunblessed/storm-extensions/main/repo.json',
    'https://raw.githubusercontent.com/doGior/doGiors-extensions/builds/repo.json',
    'https://raw.githubusercontent.com/Kitsune1234/Kitsune-extensions/builds/repo.json',
    'https://raw.githubusercontent.com/DarkDemon01/Dark-Extensions/builds/repo.json',
    'https://raw.githubusercontent.com/kraptor123/kraptor-extensions/builds/repo.json',
    'https://raw.githubusercontent.com/bnyro/cloudstream-extensions/builds/repo.json',
  ];

  static const RepoList defaultCloudStreamRepos = [
    {
      'name': 'CSX Mega Repo (Hindi, Urdu & Global)',
      'url': 'https://raw.githubusercontent.com/SaurabhKaperwan/CSX/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Phisher All-in-One Repo',
      'url': 'https://raw.githubusercontent.com/phisher98/cloudstream-extensions-phisher/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Hexated Global & Asian Repo',
      'url': 'https://raw.githubusercontent.com/hexated/cloudstream-extensions-hexated/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Rowdycado Movies & Series Repo',
      'url': 'https://raw.githubusercontent.com/Rowdy-Avocado/Rowdycado-Extensions/builds/repo.json',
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
      'name': 'Storm Extensions Repo',
      'url': 'https://raw.githubusercontent.com/Stormunblessed/storm-extensions/main/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'doGior Multi-Language Repo',
      'url': 'https://raw.githubusercontent.com/doGior/doGiors-extensions/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Kitsune Anime & Cartoons Repo',
      'url': 'https://raw.githubusercontent.com/Kitsune1234/Kitsune-extensions/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'DarkDemon Extensions Repo',
      'url': 'https://raw.githubusercontent.com/DarkDemon01/Dark-Extensions/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Kraptor Global Repo',
      'url': 'https://raw.githubusercontent.com/kraptor123/kraptor-extensions/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Bnyro Clean Extensions Repo',
      'url': 'https://raw.githubusercontent.com/bnyro/cloudstream-extensions/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Cs-GizliKeyif 18+ VIP',
      'url': 'https://raw.githubusercontent.com/kraptor123/Cs-GizliKeyif/builds/repo.json',
      'is18Plus': 'true',
    },
    {
      'name': 'Rowdycado NSFW 18+ VIP',
      'url': 'https://raw.githubusercontent.com/Rowdy-Avocado/Rowdycado-Extensions/builds/nsfw.json',
      'is18Plus': 'true',
    },
    {
      'name': 'Phisher NSFW 18+ VIP',
      'url': 'https://raw.githubusercontent.com/phisher98/cloudstream-extensions-phisher/builds/nsfw.json',
      'is18Plus': 'true',
    },
    {
      'name': 'Hexated NSFW 18+ VIP',
      'url': 'https://raw.githubusercontent.com/hexated/cloudstream-extensions-hexated/builds/nsfw.json',
      'is18Plus': 'true',
    },
  ];

  static const List<String> defaultStremioAddons = [
    'https://v3-cinemeta.strem.io/manifest.json',
    'https://opensubtitles-v3.strem.io/manifest.json',
    'https://torrentio.strem.fun/manifest.json',
    'https://mediafusion.elfhosted.com/manifest.json',
    'https://comet.elfhosted.com/manifest.json',
    'https://jackettio.elfhosted.com/manifest.json',
    'https://peerflix-addon.onrender.com/manifest.json',
    'https://anime-kitsu.strem.fun/manifest.json',
  ];

  static const List<String> adultStremioAddons = [
    'https://dirty-pink.ers.pw/manifest.json',
    'https://hanime-stremio.onrender.com/manifest.json',
    'https://xtremestream.elfhosted.com/manifest.json',
  ];

  static const List<String> defaultNuvioRepos = [
    'https://raw.githubusercontent.com/tapframe/nuvio-providers/main/manifest.json',
    'https://raw.githubusercontent.com/yoru-dev/nuvio-providers/main/manifest.json',
  ];

  static Future<RepoList> getAllowedCloudStreamRepos({
    bool include18 = true,
  }) async {
    final RepoList result = [];
    for (final repo in defaultCloudStreamRepos) {
      if (repo['is18Plus'] == 'true' && !include18) {
        continue;
      }
      result.add(RepoMap.from(repo));
    }
    return result;
  }

  static Future<RepoList> getAllCloudStreamRepos({
    bool include18 = true,
  }) async {
    return getAllowedCloudStreamRepos(include18: include18);
  }
}
