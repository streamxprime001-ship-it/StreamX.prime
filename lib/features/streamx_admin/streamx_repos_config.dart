// ignore_for_file: deprecated_member_use, unused_import

typedef RepoMap = Map<String, String>;
typedef RepoList = List<RepoMap>;

class StreamXAtoZRepos {
  StreamXAtoZRepos._();

  static const String firebaseUrl = 'https://streamx-prime-default-rtdb.firebaseio.com';
  static const String cloudStreamMasterIndex =
      'https://raw.githubusercontent.com/recloudstream/cs-repos/master/repos-db.json';

  static const List<String> defaultSkyStreamRepos = [
    'https://cutt.ly/sky-universe',
    'https://cutt.ly/Universe',
    'https://raw.githubusercontent.com/recloudstream/cs-repos/master/repos-db.json',
  ];

  static const RepoList defaultCloudStreamRepos = [
    {
      'name': 'Phisher All-in-One Hindi & Global Repo',
      'url': 'https://raw.githubusercontent.com/phisher98/cloudstream-extensions-phisher/refs/heads/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'CSX Mega Repo (Hindi & Global)',
      'url': 'https://raw.githubusercontent.com/SaurabhKaperwan/CSX/builds/CS.json',
      'is18Plus': 'false',
    },
    {
      'name': 'CNC Verse Indian & Hindi Dramas',
      'url': 'https://raw.githubusercontent.com/NivinCNC/CNCVerse-Cloud-Stream-Extension/refs/heads/builds/CNC.json',
      'is18Plus': 'false',
    },
    {
      'name': 'MegaRepo Global Collection',
      'url': 'https://raw.githubusercontent.com/self-similarity/MegaRepo/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'CartoonyRepo Kids & Cartoons',
      'url': 'https://raw.githubusercontent.com/med1245/cartoonyrepo/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'AniyomiCompat Anime & Cartoons',
      'url': 'https://raw.githubusercontent.com/CranberrySoup/AniyomiCompatExtension/master/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Cinephile Movies & Series',
      'url': 'https://raw.githubusercontent.com/rockhero1234/cinephile/refs/heads/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Raghav Hindi & Global Repo',
      'url': 'https://raw.githubusercontent.com/KSHITIJ8473/raghav/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'IndoStream Asian & Global',
      'url': 'https://raw.githubusercontent.com/TeKuma25/IndoStream/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Redowan CloudStream Repo',
      'url': 'https://raw.githubusercontent.com/redowan99/Redowan-CloudStream/master/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Storm Extensions Repo',
      'url': 'https://raw.githubusercontent.com/redblacker8/storm-ext/refs/heads/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'doGior Multi-Language Repo',
      'url': 'https://raw.githubusercontent.com/doGior/doGiorsHadEnough/refs/heads/heads/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Cs-Karma Extensions Repo',
      'url': 'https://raw.githubusercontent.com/Kraptor123/cs-Karma/refs/heads/master/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'ReflexRepo Movies & TV',
      'url': 'https://raw.githubusercontent.com/Reflex755/ReflexRepo/refs/heads/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'CloudStream Official English',
      'url': 'https://raw.githubusercontent.com/recloudstream/cloudstream-extensions/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'CloudStream Multilingual Global',
      'url': 'https://raw.githubusercontent.com/recloudstream/cloudstream-extensions-multilingual/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Rowdycado Global Movies & Series',
      'url': 'https://raw.githubusercontent.com/Rowdy-Avocado/Rowdycado-Extensions/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'LikDev South Asian & Indian Repo',
      'url': 'https://raw.githubusercontent.com/LikDev-256/likdev256-tamil-providers/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'HindFlix Bollywood & Dramas Repo',
      'url': 'https://raw.githubusercontent.com/HINDFLIX/hindflix-providers/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Hexated Asian & Pakistani Dramas',
      'url': 'https://raw.githubusercontent.com/hexated/cloudstream-extensions-hexated/builds/repo.json',
      'is18Plus': 'false',
    },
    {
      'name': 'Cs-GizliKeyif 18+ VIP',
      'url': 'https://raw.githubusercontent.com/Kraptor123/Cs-GizliKeyif/refs/heads/master/repo.json',
      'is18Plus': 'true',
    },
    {
      'name': 'Phisher NSFW 18+ VIP',
      'url': 'https://raw.githubusercontent.com/phisher98/cloudstream-extensions-phisher/refs/heads/builds/nsfw.json',
      'is18Plus': 'true',
    },
    {
      'name': 'Rowdycado NSFW 18+ VIP',
      'url': 'https://raw.githubusercontent.com/Rowdy-Avocado/Rowdycado-Extensions/builds/nsfw.json',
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
    'https://94c8cb9f702d-tmdb-addon.baby-beamup.club/manifest.json',
    'https://webstreamr.hayd.uk/manifest.json',
    'https://nuviostreams.hayd.uk/manifest.json',
    'https://stremify.elfhosted.com/manifest.json',
    'https://cyberflix.elfhosted.com/manifest.json',
    'https://tmdb.elfhosted.com/manifest.json',
    'https://streaming-catalogs.elfhosted.com/manifest.json',
    'https://trakt.dexter21767.com/manifest.json',
    'https://oriental-catalog.elfhosted.com/manifest.json',
  ];

  static const List<String> adultStremioAddons = [
    'https://hanime-stremio.onrender.com/manifest.json',
    'https://xtremestream.elfhosted.com/manifest.json',

    {
      'name': 'Phisher 18+ NSFW VIP',
      'url': 'https://raw.githubusercontent.com/phisher98/cloudstream-extensions-nsfw/builds/repo.json',
      'is18Plus': 'true',
    },
    {
      'name': 'KekikAkademi 18+ VIP',
      'url': 'https://raw.githubusercontent.com/keyiflerolsun/Kekik-cloudstream/builds/repo.json',
      'is18Plus': 'true',
    },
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
