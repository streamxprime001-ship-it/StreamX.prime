import '../../streamx_admin/streamx_firebase_service.dart';
import '../../../../core/domain/entity/multimedia_item.dart';
import 'dart:async';
import 'dart:io';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/extensions/extension_manager.dart';
import '../../../../core/storage/storage_service.dart';
import '../../../../core/extensions/base_provider.dart';
import '../../../../core/network/clearance/clearance.dart';
import '../../../../core/network/clearance/site_checks.dart';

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
    state = const HomeLoading();

    final activeProvider = ref.read(activeProviderProvider);
    final allProviders = ref.read(extensionManagerProvider);
    if (activeProvider == null && allProviders.isEmpty) {
      state = const HomeNoProvider();
      return;
    }

    try {
      final ordered = <SkyStreamProvider>[];
      if (activeProvider != null) ordered.add(activeProvider);
      for (final p in allProviders) {
        if (!ordered.any((e) => e.name == p.name)) {
          ordered.add(p);
        }
      }

      final merged = <String, List<MultimediaItem>>{};
      if (ordered.isNotEmpty) {
        final firstItems = await ordered.first.getHome();
        if (!_isCurrent(token)) return;
        firstItems.forEach((k, v) {
          if (v.isNotEmpty) merged[k] = v;
        });
        if (merged.isNotEmpty) {
          state = HomeSuccess(Map<String, List<MultimediaItem>>.from(merged));
        }
      }

      if (ordered.length > 1) {
        final show18 = StreamXFirebaseService.instance.show18PlusOnHome;
      final safeOrdered = ordered.where((p) {
        final n = p.name.toLowerCase();
        final isAdult = n.contains('18+') || n.contains('adult') || n.contains('xxx') || n.contains('porn') || n.contains('gizli');
        return !isAdult || show18;
      }).toList();
      final extra = safeOrdered.skip(1).toList();
        final batch = await Future.wait(
          extra.map((p) async {
            try {
              final data = await p.getHome().timeout(const Duration(seconds: 12));
              return MapEntry(p.name, data);
            } catch (_) {
              return MapEntry(p.name, <String, List<MultimediaItem>>{});
            }
          }),
        );
        if (!_isCurrent(token)) return;
        for (final entry in batch) {
          entry.value.forEach((k, v) {
            if (v.isNotEmpty) {
              final key = merged.containsKey(k) ? '${entry.key} • $k' : k;
              merged[key] = v;
            }
          });
        }
      }

      if (merged.isEmpty && activeProvider != null) {
        final check = _unclearedCheck(activeProvider);
        if (check != null) {
          state = HomeError('${check.site} needs a check');
          return;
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
