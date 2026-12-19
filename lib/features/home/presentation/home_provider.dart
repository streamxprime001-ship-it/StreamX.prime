import '../../streamx_admin/streamx_firebase_service.dart';
import '../../../core/domain/entity/multimedia_item.dart';
import 'dart:async';
import 'dart:io';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/extensions/extension_manager.dart';
import '../../../core/storage/storage_service.dart';
import '../../../core/extensions/base_provider.dart';
import '../../../core/network/clearance/clearance.dart';
import '../../../core/network/clearance/site_checks.dart';

import '../../../core/services/tmdb_service.dart';
import '../../../core/network/dio_client_provider.dart';
import '../../../core/addons/data/addon_repository.dart';
import '../../addons/presentation/addon_providers.dart';
import '../../../core/cloudstream/cloudstream_provider.dart';
import '../../../core/addons/models/addon_manifest.dart';
import '../../../core/router/app_router.dart';
import '../../addons/presentation/addon_catalog_screen.dart';
import '../../addons/presentation/addons_screen.dart';
import './home_state.dart';

part 'home_provider.g.dart';

@riverpod
class HomeData extends _$HomeData {
  /// Retires superseded fetches. The notifier instance outlives a rebuild, so
  /// bumping this in [build] also cancels a fetch that is still in flight for
  /// the provider the user just switched away from — otherwise its late result
  /// lands on top of the grid the user is already looking at.
  int _fetchToken = 0;

  // ignore: riverpod_lint/avoid_public_notifier_properties
  /// When the current fetch began: the checks Home's plugin met since are
  /// Home's to show.
  ///
  /// Outside the state on purpose: Home's screen reads it once, as it builds
  /// the wait, and it moves with every fetch, so as state it would rebuild
  /// Home for a value nothing on screen shows.
  DateTime? fetchStartedAt;

  StreamSubscription<void>? _checks;

  @override
  HomeState build() {
    _fetchToken++;
    final activeProvider = ref.watch(activeProviderProvider);
    final allExt = ref.watch(extensionManagerProvider);
    ref.watch(addonRepositoryProvider);
    if (activeProvider == null && allExt.isEmpty) {
      return const HomeNoProvider();
    }
    final target = activeProvider ?? (allExt.isNotEmpty ? allExt.first : null);
    if (target != null) _watchChecks(target);

    // Start initial fetch. The screen reads the start as it builds the wait,
    // before the fetch runs.
    fetchStartedAt = _now();
    Future.microtask(() => fetch());
    return const HomeLoading();
  }

  Future<void> fetch() async {
    final token = ++_fetchToken;
    fetchStartedAt = _now();
    // _sxStop18Bg
    if (StreamXFirebaseService.instance.show18PlusOnHome) {
      state = HomeSuccess(<String, List<MultimediaItem>>{});
      return;
    }
    state = const HomeLoading();

    final activeProvider = ref.read(activeProviderProvider);
    final allProviders = ref.read(extensionManagerProvider);
    if (activeProvider == null && allProviders.isEmpty) {
      state = const HomeNoProvider();
      return;
    }

    try {
      final rawList = <SkyStreamProvider>[];
      if (activeProvider != null) rawList.add(activeProvider);
      for (final p in allProviders) {
        if (!rawList.any((e) => e.name == p.name)) {
          rawList.add(p);
        }
      }
      final show18 = StreamXFirebaseService.instance.show18PlusOnHome;
    bool isAdultText(String raw) {
      final t = raw.toLowerCase();
      const bad = [
        '18+', 'adult', 'xxx', 'porn', 'hentai', 'hanime', 'ecchi', 'erotic',
        'nsfw', 'jav', 'ahegao', 'anal', 'bdsm', 'boob', 'breast', 'blowjob',
        'blow job', 'bondage', 'yuri', 'yaoi', 'creampie', 'incest', 'tentacle',
        'furry', 'milf', 'mylf', 'lesbian', 'ebony', 'interracial', 'pissing',
        'riding', 'bbw', 'big ass', 'uncensored', 'fetish', 'nude', 'gizli', 'dirty', 'rowdycado', '3xchina', 'missav', 'spankbang', 'xhamster', 'eporner', 'porntrex', 'hqporner', 'beeg', 'tnaflix', 'txxx', 'vjav', 'supjav', 'javhd', 'netflav', 'avple', '85po', '91porn', 'madou', 'njav', 'jable', 'ullu', 'altbalaji', 'kooku', 'primeplay', 'voovi', 'gizli', 'porn',
      ];
      return bad.any(t.contains);
    }
    bool isAnimeName(String raw) {
      final t = raw.toLowerCase();
      const keys = ['anime', 'ani', 'manga', 'crunchy', 'gogo', 'zoro', 'hianime', 'otaku', 'donghua'];
      return keys.any(t.contains);
    }
    final filtered = rawList.where((p) {
    final lower = p.name.toLowerCase();
    if (lower.contains('3xchina')) return false;
    final isAdult = isAdultText(p.name);
    return show18 ? (isAdult || lower.contains('nuvio') || lower.contains('stremio') || lower.contains('sky')) : (!isAdult && (activeProvider != null || lower.contains('nuvio') || lower.contains('stremio') || lower.contains('webstreamr')));
  }).toList();
  List<SkyStreamProvider> ordered;
  if (show18) {
    int adultScore(String name) {
      final n = name.toLowerCase();
      if (n.contains('viral') || n.contains('hd') || n.contains('4k') || n.contains('clip') || n.contains('desi') || n.contains('pak') || n.contains('punjabi') ||
          n.contains('viral') || n.contains('ullu') || n.contains('altbalaji') ||
          n.contains('kooku') || n.contains('primeplay') || n.contains('voovi') ||
          n.contains('indian')) return 0;
      if (n.contains('missav') || n.contains('jav') || n.contains('netflav') ||
          n.contains('asian') || n.contains('doeda') || n.contains('fapix')) return 1;
      if (n.contains('eporner') || n.contains('spankbang') || n.contains('xhamster') ||
          n.contains('hqporner') || n.contains('pornhub') || n.contains('xnxx') ||
          n.contains('xvideos')) return 2;
      return 3;
    }
    ordered = [...filtered]
      ..sort((a, b) => adultScore(a.name).compareTo(adultScore(b.name)));
  } else {
      final nonAnime = filtered.where((p) => !isAnimeName(p.name)).toList();
      final animeOnly = filtered.where((p) => isAnimeName(p.name)).toList();
      ordered = [...nonAnime, ...animeOnly.take(2)];
      if (activeProvider == null && ordered.length > 1) {
        int homeRank(String name) {
          final n = name.toLowerCase();
          if (n.contains('nuvio')) return 0;
          if (n.contains('stremio') || n.contains('cinemeta') || n.contains('cyberflix') || n.contains('catalog')) return 1;
          if (n.contains('hdhub') || n.contains('uhd') || n.contains('4khd') || n.contains('webstreamr')) return 2;
          if (n.contains('allmovieland')) return 9;
          return 4;
        }
        ordered.sort((a, b) => homeRank(a.name).compareTo(homeRank(b.name)));
      }
    }
    final cat = StreamXFirebaseService.instance.selectedHomeCategory;
    bool matchesCat(String key, List<MultimediaItem> items) {
      if (!show18 && isAdultText(key)) return false;
      if (cat == 'All' || show18) return true;
        final k = key.toLowerCase();
        if (cat == 'Anime') return k.contains('anime') || k.contains('donghua') || k.contains('cartoon') || k.contains('ani');
        if (cat == 'Movies') return k.contains('movie') || k.contains('bollywood') || k.contains('hollywood') || k.contains('film') || k.contains('trending');
        if (cat == 'Series') return k.contains('series') || k.contains('drama') || k.contains('tv') || k.contains('show') || k.contains('season');
        if (cat == 'Music') return k.contains('music') || k.contains('qawwali') || k.contains('song') || k.contains('audio') || k.contains('naat');
        return true;
      }
      final merged = <String, List<MultimediaItem>>{};
      final tmdb = TmdbService(ref.read(dioClientProvider));
      if (show18) {
        final vipRes = await Future.wait([
          tmdb.multiSearch(query: 'indian romance', language: 'en-US').catchError((_) => <MultimediaItem>[]),
          tmdb.multiSearch(query: 'pakistani drama', language: 'en-US').catchError((_) => <MultimediaItem>[]),
          tmdb.multiSearch(query: 'desi viral', language: 'en-US').catchError((_) => <MultimediaItem>[]),
          tmdb.multiSearch(query: 'uncensored', language: 'en-US').catchError((_) => <MultimediaItem>[]),
          tmdb.getPopularMovies(language: 'en-US').catchError((_) => <MultimediaItem>[]),
        ]);
        final vipTitles = ['18+ VIP • Trending & Viral Now', '18+ VIP • Pakistani & Urdu Mature', '18+ VIP • Viral & Bold Videos', '18+ VIP • Uncensored Specials', '18+ VIP • Popular Tonight'];
        for (int i = 0; i < vipRes.length; i++) {
          if (vipRes[i].isNotEmpty) merged[vipTitles[i]] = vipRes[i];
        }
        if (merged.isNotEmpty) state = HomeSuccess(Map<String, List<MultimediaItem>>.from(merged));
      } else if (activeProvider == null) {
        final fastRes = await Future.wait([
          tmdb.getTrending(language: 'en-US').catchError((_) => <MultimediaItem>[]),
          tmdb.getPopularMovies(language: 'en-US').catchError((_) => <MultimediaItem>[]),
          tmdb.getTopRated(language: 'en-US').catchError((_) => <MultimediaItem>[]),
          tmdb.getPopularTV(language: 'en-US').catchError((_) => <MultimediaItem>[]),
          tmdb.getTrendingTV(language: 'en-US').catchError((_) => <MultimediaItem>[]),
          tmdb.getNowPlayingMovies(language: 'en-US').catchError((_) => <MultimediaItem>[]),
        ]);
        final rows = [
          MapEntry('Trending Now', fastRes[0]),
          MapEntry('Popular Movies', fastRes[1]),
          MapEntry('Top Rated Movies', fastRes[2]),
          MapEntry('Popular TV & Dramas', fastRes[3]),
          MapEntry('Trending Series', fastRes[4]),
          MapEntry('Now Playing', fastRes[5]),
        ];
        for (final r in rows) {
          if (r.value.isNotEmpty && matchesCat(r.key, r.value)) merged[r.key] = r.value;
        }
        if (merged.isNotEmpty) {
          state = HomeSuccess(Map<String, List<MultimediaItem>>.from(merged));
        }
      }
      if (ordered.isNotEmpty) {
        try {
          final firstItems = await ordered.first.getHome().timeout(const Duration(seconds: 6));
          if (!_isCurrent(token)) return;
          firstItems.forEach((k, v) {
            if (v.isNotEmpty && matchesCat(k, v)) merged[k] = v;
          });
          if (merged.isNotEmpty) {
            state = HomeSuccess(Map<String, List<MultimediaItem>>.from(merged));
          }
        } catch (_) {}
      }
      if (ordered.length > 1) {
        final extra = ordered.skip(1).toList();
        final step = show18 ? 2 : 3;
        for (int i = 0; i < extra.length; i += step) {
          if (!_isCurrent(token)) return;
          final slice = extra.skip(i).take(step).toList();
          final batch = await Future.wait(
            slice.map((p) async {
              try {
                final data = await p.getHome().timeout(const Duration(seconds: 6));
                return MapEntry(p.name, data);
              } catch (_) {
                return MapEntry(p.name, <String, List<MultimediaItem>>{});
              }
            }),
          );
          if (!_isCurrent(token)) return;
          bool changed = false;
          for (final entry in batch) {
          int addedForProv = 0;
          final limitAnime = !show18 && isAnimeName(entry.key);
          entry.value.forEach((k, v) {
            if (limitAnime && addedForProv >= 2) return;
            if (v.isNotEmpty && matchesCat(k, v)) {
              final key = merged.containsKey(k) ? '${entry.key} • $k' : k;
              merged[key] = v;
              changed = true;
              addedForProv++;
            }
          });
        }
        if (changed && merged.isNotEmpty) {
            state = HomeSuccess(Map<String, List<MultimediaItem>>.from(merged));
          }
        }
      }
      if (merged.isEmpty && activeProvider != null) {
        final check = _unclearedCheck(activeProvider);
        if (check != null) {
          state = HomeError('${check.site} needs a check');
          return;
        }
      }
      // Load Stremio Add-on Catalogs (Normal Home = non-adult Stremio, 18+ VIP = Adult Stremio + CloudStream 18+)
      final stremioAddons = ref.read(addonRepositoryProvider).enabled;
      final stremioCatalogs = <MapEntry<ManagedAddon, AddonCatalog>>[];
      for (final addon in stremioAddons) {
        final manifest = addon.manifest;
        if (manifest == null || !manifest.hasResource('catalog')) continue;
        final addonTag = '${manifest.name} ${addon.manifestUrl}';
        final addonIs18 = isAdultText(addonTag);
        for (final catalog in manifest.catalogs) {
          if (catalog.requiresSearch || catalog.requiresOtherExtra) continue;
          final catIs18 = addonIs18 || isAdultText('${catalog.name} ${catalog.id}');
          if (show18 ? catIs18 : !catIs18) {
            stremioCatalogs.add(MapEntry(addon, catalog));
          }
        }
      }
      for (int i = 0; i < stremioCatalogs.length; i += 3) {
        if (!_isCurrent(token)) return;
        final slice = stremioCatalogs.skip(i).take(3).toList();
        final catRes = await Future.wait(
          slice.map((entry) async {
            try {
              final r = await ref.read(
                addonCatalogItemsProvider(
                  entry.key.manifestUrl,
                  entry.value.type,
                  entry.value.id,
                ).future,
              ).timeout(const Duration(seconds: 7));
              final items = r.items.map((e) => e.toMultimediaItem()).toList();
              final title = '${entry.key.manifest?.name ?? 'Stremio'} • ${entry.value.name}';
              return MapEntry(title, items);
            } catch (_) {
              return const MapEntry('', <MultimediaItem>[]);
            }
          }),
        );
        if (!_isCurrent(token)) return;
        bool stremioAdded = false;
        for (final cr in catRes) {
          if (cr.key.isNotEmpty && cr.value.isNotEmpty && matchesCat(cr.key, cr.value)) {
            merged[cr.key] = cr.value;
            stremioAdded = true;
          }
        }
        if (stremioAdded && merged.isNotEmpty) {
          state = HomeSuccess(Map<String, List<MultimediaItem>>.from(merged));
        }
      }
      state = HomeSuccess(merged);
    } catch (e) {
      if (!_isCurrent(token)) return;
      // A dead network must still reach the localized offline page rather than
      // a raw exception string, which is all the probe used to buy us.
      state = _looksOffline(e) ? const HomeOffline() : HomeError(e.toString());
    }
  }

  DateTime _now() {
    final clearance = Clearance.instance;
    return clearance.isReady ? clearance.checks.now : DateTime.now();
  }

  /// The check [provider] met during this fetch, while it isn't cleared.
  SiteCheck? _unclearedCheck(SkyStreamProvider provider) {
    final clearance = Clearance.instance;
    final started = fetchStartedAt;
    if (!clearance.isReady || started == null) return null;
    final check = clearance.checks.latestFor(
      provider.checkSource,
      since: started,
    );
    return check == null || check.state == CheckState.cleared ? null : check;
  }

  /// Fetches again when the site Home's plugin waits on clears after the
  /// fetch gave up on it: Verify, or a kept page that cleared later.
  void _watchChecks(SkyStreamProvider provider) {
    unawaited(_checks?.cancel());
    final clearance = Clearance.instance;
    final source = provider.checkSource;
    if (!clearance.isReady || source == null) return;
    _checks = clearance.checks.changes.listen((_) {
      final started = fetchStartedAt;
      if (started == null || state is! HomeError) return;
      final check = clearance.checks.latestFor(source, since: started);
      if (check?.state == CheckState.cleared) unawaited(fetch());
    });
    ref.onDispose(() => unawaited(_checks?.cancel()));
  }

  /// False once this fetch has been superseded, or once the provider has been
  /// disposed — a post-dispose `state =` throws `UnmountedRefException` on
  /// Riverpod 3.
  bool _isCurrent(int token) => token == _fetchToken && ref.mounted;

  /// The scraper wraps its failures in a plain `Exception`, so the type is
  /// often gone by the time it reaches here; match on the text too.
  static bool _looksOffline(Object error) {
    if (error is SocketException ||
        error is HandshakeException ||
        error is TimeoutException) {
      return true;
    }
    final text = error.toString();
    return text.contains('SocketException') ||
        text.contains('HandshakeException') ||
        text.contains('TimeoutException') ||
        text.contains('Failed host lookup') ||
        text.contains('Network is unreachable') ||
        text.contains('Connection refused') ||
        text.contains('Connection reset') ||
        text.contains('Connection timed out') ||
        text.contains('connectionError');
  }
}

@riverpod
class HomeFilter extends _$HomeFilter {
  @override
  ProviderType? build() {
    final storage = ref.read(storageServiceProvider);
    final saved = storage.getHomeCategory();
    if (saved != null) {
      try {
        return ProviderType.values.firstWhere((e) => e.name == saved);
      } catch (_) {}
    }
    return null;
  }

  Future<void> setFilter(ProviderType? type) async {
    state = type;
    final storage = ref.read(storageServiceProvider);
    await storage.setHomeCategory(type?.name);
  }
}
