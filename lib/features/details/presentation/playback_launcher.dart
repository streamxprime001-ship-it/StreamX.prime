import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/domain/entity/multimedia_item.dart';
import '../../../core/logger/app_logger.dart';
import '../../../core/router/app_router.dart';
import '../../../core/services/external_player_service.dart';
import '../../../core/extensions/extension_manager.dart';
import '../../../core/extensions/base_provider.dart';
import '../../../core/extensions/providers.dart';
import '../../settings/presentation/player_settings_provider.dart';

import 'package:collection/collection.dart';

import 'details_controller.dart';
import '../../../core/services/download_service.dart';
import '../../../shared/widgets/loading_dialog.dart';
import '../../../core/utils/app_utils.dart';

import 'package:skystream/l10n/generated/app_localizations.dart';

import '../../../core/services/notification_service.dart';

part 'playback_launcher.g.dart';

@Riverpod(keepAlive: true)
PlaybackLauncher playbackLauncher(Ref ref) {
  return PlaybackLauncher(ref);
}

class PlaybackLauncher {
  final Ref _ref;

  PlaybackLauncher(this._ref);

  /// Whether a player is already up over the screen [context] belongs to: a
  /// Details action under it - a key that reached a covered button - must not
  /// launch a second one. Logged when it happens, so a report shows how a
  /// covered button was reached.
  static bool _playerAlreadyUp(BuildContext context) {
    if (!playerRouteIsOnTop(GoRouter.of(context))) return false;
    talker.info('Playback: ignored a launch from under the playing player');
    return true;
  }

  Future<void> play(
    BuildContext context,
    String url, {
    required MultimediaItem baseItem,
    MultimediaItem? detailedItem,
    Episode? episode,
  }) async {
    // Ignore a covered Details action before download lookup or resolution.
    if (_playerAlreadyUp(context)) return;
    final settings = await _ref.read(playerSettingsProvider.future);
    if (!context.mounted) return;

    // Smart Intercept: Check if this item/episode is downloaded
    final itemToCheck = detailedItem ?? baseItem;
    final resolvedEpisode =
        episode ?? itemToCheck.episodes?.firstWhereOrNull((e) => e.url == url);
    final downloadService = _ref.read(downloadServiceProvider);
    final localFile = await downloadService.getDownloadedFile(
      itemToCheck,
      episode: resolvedEpisode,
    );
    if (!context.mounted) return;

    final String finalUrl = AppUtils.normalizeUrl(localFile?.path ?? url);

    if (settings.preferredPlayer != null) {
      if (baseItem.url.isNotEmpty) {
        _ref
            .read(detailsControllerProvider(baseItem.url).notifier)
            .setLaunching(true);
      }
      await _launchExternal(
        context,
        finalUrl,
        detailedItem ?? baseItem,
        settings.preferredPlayer!,
      ).whenComplete(() {
        if (baseItem.url.isNotEmpty) {
          _ref
              .read(detailsControllerProvider(baseItem.url).notifier)
              .setLaunching(false);
        }
      });
    } else {
      await _openInternal(
        context,
        detailedItem ?? baseItem,
        finalUrl,
        episode: resolvedEpisode,
      );
    }
  }

  /// Opens an already-resolved link in whichever player the user chose.
  ///
  /// [play] is for a URL that still has to go through a provider; this is for
  /// the source sheets, which have done that themselves. [streams] is the
  /// picker's list with the tapped row first: an external player only ever
  /// receives that first entry, the internal one keeps the rest as failover
  /// candidates. Callers with nothing resolved — a livestream whose item URL
  /// is the link — pass an empty list and a playable [videoUrl].
  Future<void> playResolved(
    BuildContext context, {
    required MultimediaItem item,
    required String videoUrl,
    Episode? episode,
    List<StreamResult> streams = const <StreamResult>[],
  }) async {
    if (_playerAlreadyUp(context)) return;
    // Read through the snapshot when the provider is already warm. Callers pop
    // themselves before handing over, and an await here would resume against a
    // context on its way out.
    final PlayerSettings settings =
        _ref.read(playerSettingsProvider).value ??
        await _ref.read(playerSettingsProvider.future);
    if (!context.mounted) return;

    final playerId = settings.preferredPlayer;
    if (playerId == null) {
      await _openInternal(
        context,
        item,
        videoUrl,
        episode: episode,
        preloadedStreams: streams,
      );
      return;
    }

    await _launchStream(
      context,
      streams.isEmpty
          ? StreamResult(url: videoUrl, source: 'Direct')
          : streams.first,
      item,
      videoUrl,
      playerId,
      episode: episode,
      preloadedStreams: streams,
    );
  }

  /// Hands [videoUrl] to the built-in player.
  ///
  /// Every fallback in this class ends here, so a stream list resolved once is
  /// not thrown away when the external hand-off is the thing that failed.
  Future<void> _openInternal(
    BuildContext context,
    MultimediaItem item,
    String videoUrl, {
    Episode? episode,
    List<StreamResult> preloadedStreams = const <StreamResult>[],
  }) async {
    // Recheck after asynchronous lookups and external-player fallbacks.
    if (_playerAlreadyUp(context)) return;

    final List<StreamResult> resolvedStreams = List<StreamResult>.of(preloadedStreams);

    // Multi-Engine Hindi-First Auto-Search on Play so player never fails on 1 dead server
    if (resolvedStreams.isEmpty &&
        !AppUtils.isLocalFile(videoUrl) &&
        item.contentType != MultimediaContentType.livestream) {
      bool isCanceled = false;
      final dialog = LoadingDialog.open(
        context,
        message: 'Opening server...',
        onCancel: () => isCanceled = true,
      );
      try {
        final manager = _ref.read(extensionManagerProvider.notifier);
        final allProvs = manager.getAllProviders();

        // 1. Find the EXACT server/extension where the user clicked this title
        SkyStreamProvider? primaryProv;
        if (item.provider != null && item.provider!.trim().isNotEmpty) {
          final val = item.provider!.trim();
          final valLow = val.toLowerCase();
          for (final p in allProvs) {
            if (p.packageName == val ||
                p.name == val ||
                p.packageName.toLowerCase() == valLow ||
                p.name.toLowerCase() == valLow ||
                p.packageName.toLowerCase().endsWith('|$valLow')) {
              primaryProv = p;
              break;
            }
          }
        }
        primaryProv ??= _ref.read(activeProviderProvider);

        // 2. Load directly from the item's own server FIRST
        if (primaryProv != null) {
          try {
            final pStreams = await primaryProv
                .loadStreams(videoUrl)
                .timeout(const Duration(seconds: 16));
            resolvedStreams.addAll(pStreams);
          } catch (_) {}
        }

        bool isAdultProvider(SkyStreamProvider p) {
          final n = '${p.name} ${p.packageName}'.toLowerCase();
          return n.contains('18') ||
              n.contains('nsfw') ||
              n.contains('adult') ||
              n.contains('xxx') ||
              n.contains('porn') ||
              n.contains('jav') ||
              n.contains('hentai') ||
              n.contains('hanime') ||
              n.contains('erotic') ||
              n.contains('dirty') ||
              n.contains('xtreme');
        }

        bool hasHindiOrUrdu(StreamResult s) {
          final label = '${s.toString()} ${s.url}'.toLowerCase();
          return label.contains('hindi') ||
              label.contains('hin') ||
              label.contains('dual') ||
              label.contains('urdu') ||
              label.contains('bollywood');
        }

        String normTitle(String raw) => raw
            .toLowerCase()
            .replaceAll(RegExp(r'\(\d{4}\)'), '')
            .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();

        bool isExactSameTitle(
            MultimediaItem candidate, String targetNorm, int? targetYear) {
          final candNorm = normTitle(candidate.title);
          if (candNorm.isEmpty || targetNorm.isEmpty) return false;
          if (candNorm != targetNorm) return false;
          if (targetYear != null && candidate.year != null) {
            if ((targetYear - candidate.year!).abs() > 1) return false;
          }
          return true;
        }

        int provPriority(SkyStreamProvider p) {
          final n = '${p.name} ${p.packageName}'.toLowerCase();
          if (n.contains('hindi') ||
              n.contains('hdhub') ||
              n.contains('4khd') ||
              n.contains('uhd') ||
              n.contains('vega') ||
              n.contains('moviesmod') ||
              n.contains('bolly') ||
              n.contains('desire') ||
              n.contains('katmovie')) return 0;
          if (n.contains('nuvio') ||
              n.contains('torrentio') ||
              n.contains('mediafusion') ||
              n.contains('comet') ||
              n.contains('csx') ||
              n.contains('phisher')) return 1;
          return 2;
        }

        final metaBlob =
            '${item.title} ${item.url} ${item.description ?? ''} ${(item.tags ?? const []).join(' ')}'
                .toLowerCase();
        final wantAdult = item.isAdult ||
            (primaryProv != null && isAdultProvider(primaryProv)) ||
            RegExp(r'\b(18\+|xxx|porn|nsfw|jav|hentai|sex|nude|adult)\b')
                .hasMatch(metaBlob);
        final targetNorm = normTitle(item.title);

        // 3. For Hollywood/non-Hindi MOVIES: if primary server has streams but none are Hindi,
        // do a fast 5s check on top 4 Hindi-dub servers for the EXACT same movie & year.
        if (!wantAdult &&
            !isCanceled &&
            item.contentType == MultimediaContentType.movie &&
            resolvedStreams.isNotEmpty &&
            !resolvedStreams.any(hasHindiOrUrdu)) {
          final hindiProvs = allProvs
              .where((p) =>
                  p.packageName != primaryProv?.packageName &&
                  p.hasSearch &&
                  !isAdultProvider(p) &&
                  provPriority(p) == 0)
              .take(4)
              .toList();
          if (hindiProvs.isNotEmpty) {
            final hindiStreams = <StreamResult>[];
            await Future.wait(hindiProvs.map((p) async {
              try {
                final results = await p
                    .search(item.title)
                    .timeout(const Duration(seconds: 5));
                final exact = results
                    .where((r) => isExactSameTitle(r, targetNorm, item.year))
                    .toList();
                if (exact.isEmpty) return;
                final found = await p
                    .loadStreams(exact.first.url)
                    .timeout(const Duration(seconds: 6));
                hindiStreams.addAll(found.where(hasHindiOrUrdu));
              } catch (_) {}
            }));
            if (hindiStreams.isNotEmpty) {
              resolvedStreams.insertAll(0, hindiStreams);
            }
          }
        }

        // 4. ONLY if primary server returned 0 streams AND not 18+,
        // search fallback servers for the EXACT same title & year.
        if (resolvedStreams.isEmpty && !wantAdult && !isCanceled) {
          final fallbackPool = allProvs
              .where((p) =>
                  p.packageName != primaryProv?.packageName &&
                  p.hasSearch &&
                  !isAdultProvider(p))
              .toList()
            ..sort((a, b) => provPriority(a).compareTo(provPriority(b)));

          final limitedPool = fallbackPool.take(8).toList();
          for (int i = 0; i < limitedPool.length; i += 4) {
            if (isCanceled || !context.mounted || resolvedStreams.isNotEmpty) {
              break;
            }
            final batch = limitedPool.skip(i).take(4).toList();
            await Future.wait(batch.map((p) async {
              try {
                final results = await p
                    .search(item.title)
                    .timeout(const Duration(seconds: 7));
                final exact = results
                    .where((r) => isExactSameTitle(r, targetNorm, item.year))
                    .toList();
                if (exact.isEmpty) return;
                var found = await p
                    .loadStreams(exact.first.url)
                    .timeout(const Duration(seconds: 9));
                if (found.isEmpty) {
                  final det = await p
                      .getDetails(exact.first.url)
                      .timeout(const Duration(seconds: 7));
                  if (det.episodes != null && det.episodes!.isNotEmpty) {
                    final targetEp = episode == null
                        ? det.episodes!.first
                        : det.episodes!.firstWhere(
                            (e) =>
                                e.episode == episode.episode &&
                                (episode.season == null ||
                                    e.season == episode.season),
                            orElse: () => det.episodes!.first,
                          );
                    found = await p
                        .loadStreams(targetEp.url)
                        .timeout(const Duration(seconds: 9));
                  }
                }
                if (found.isNotEmpty) {
                  resolvedStreams.addAll(found);
                }
              } catch (_) {}
            }));
          }
        }

        // 5. Prefer Hindi/Urdu track on that exact movie, then 1080p/720p
        int streamScore(StreamResult s) {
          int score = 0;
          if (hasHindiOrUrdu(s)) score -= 100;
          final label = '${s.toString()} ${s.url}'.toLowerCase();
          if (label.contains('1080p') || label.contains('720p')) score -= 25;
          return score;
        }

        resolvedStreams.sort((a, b) => streamScore(a).compareTo(streamScore(b)));
      } catch (_) {
      } finally {
        if (context.mounted && !isCanceled) {
          LoadingDialog.close(dialog);
        }
      }

      if (isCanceled || !context.mounted) return;
    }

    if (_playerAlreadyUp(context)) return;
    final settings = await _ref.read(playerSettingsProvider.future);
    if (!context.mounted) return;

    // Smart Intercept: Check if this item/episode is downloaded
    final itemToCheck = detailedItem ?? baseItem;
    final resolvedEpisode =
        episode ?? itemToCheck.episodes?.firstWhereOrNull((e) => e.url == url);
    final downloadService = _ref.read(downloadServiceProvider);
    final localFile = await downloadService.getDownloadedFile(
      itemToCheck,
      episode: resolvedEpisode,
    );
    if (!context.mounted) return;

    final String finalUrl = AppUtils.normalizeUrl(localFile?.path ?? url);

    if (settings.preferredPlayer != null) {
      if (baseItem.url.isNotEmpty) {
        _ref
            .read(detailsControllerProvider(baseItem.url).notifier)
            .setLaunching(true);
      }
      await _launchExternal(
        context,
        finalUrl,
        detailedItem ?? baseItem,
        settings.preferredPlayer!,
      ).whenComplete(() {
        if (baseItem.url.isNotEmpty) {
          _ref
              .read(detailsControllerProvider(baseItem.url).notifier)
              .setLaunching(false);
        }
      });
    } else {
      await _openInternal(
        context,
        detailedItem ?? baseItem,
        finalUrl,
        episode: resolvedEpisode,
      );
    }
  }

  /// Opens an already-resolved link in whichever player the user chose.
  ///
  /// [play] is for a URL that still has to go through a provider; this is for
  /// the source sheets, which have done that themselves. [streams] is the
  /// picker's list with the tapped row first: an external player only ever
  /// receives that first entry, the internal one keeps the rest as failover
  /// candidates. Callers with nothing resolved — a livestream whose item URL
  /// is the link — pass an empty list and a playable [videoUrl].
  Future<void> playResolved(
    BuildContext context, {
    required MultimediaItem item,
    required String videoUrl,
    Episode? episode,
    List<StreamResult> streams = const <StreamResult>[],
  }) async {
    if (_playerAlreadyUp(context)) return;
    // Read through the snapshot when the provider is already warm. Callers pop
    // themselves before handing over, and an await here would resume against a
    // context on its way out.
    final PlayerSettings settings =
        _ref.read(playerSettingsProvider).value ??
        await _ref.read(playerSettingsProvider.future);
    if (!context.mounted) return;

    final playerId = settings.preferredPlayer;
    if (playerId == null) {
      await _openInternal(
        context,
        item,
        videoUrl,
        episode: episode,
        preloadedStreams: streams,
      );
      return;
    }

    await _launchStream(
      context,
      streams.isEmpty
          ? StreamResult(url: videoUrl, source: 'Direct')
          : streams.first,
      item,
      videoUrl,
      playerId,
      episode: episode,
      preloadedStreams: streams,
    );
  }

  /// Hands [videoUrl] to the built-in player.
  ///
  /// Every fallback in this class ends here, so a stream list resolved once is
  /// not thrown away when the external hand-off is the thing that failed.
  Future<void> _openInternal(
    BuildContext context,
    MultimediaItem item,
    String videoUrl, {
    Episode? episode,
    List<StreamResult> preloadedStreams = const <StreamResult>[],
  }) async {
    // Recheck after asynchronous lookups and external-player fallbacks.
    if (_playerAlreadyUp(context)) return;

    final List<StreamResult> resolvedStreams = List<StreamResult>.of(preloadedStreams);

    // Multi-Engine Hindi-First Auto-Search on Play so player never fails on 1 dead server
    if (resolvedStreams.isEmpty &&
        !AppUtils.isLocalFile(videoUrl) &&
        item.contentType != MultimediaContentType.livestream) {
      bool isCanceled = false;
      final dialog = LoadingDialog.open(
        context,
        message: 'Searching Hindi & All 4 Engines...',
        onCancel: () => isCanceled = true,
      );
      try {
        final manager = _ref.read(extensionManagerProvider.notifier);
        SkyStreamProvider? primaryProv;
        if (item.provider != null) {
          try {
            final val = item.provider!;
            primaryProv = manager.getAllProviders().firstWhere(
              (p) => p.packageName == val || p.name == val,
            );
          } catch (_) {}
        }
        primaryProv ??= _ref.read(activeProviderProvider);

        if (primaryProv != null) {
          try {
            final pStreams = await primaryProv
                .loadStreams(videoUrl)
                .timeout(const Duration(seconds: 12));
            resolvedStreams.addAll(pStreams);
          } catch (_) {}
        }

        int provPriority(SkyStreamProvider p) {
          final n = '${p.name} ${p.packageName}'.toLowerCase();
          if (n.contains('hindi') || n.contains('hdhub') || n.contains('4khd') ||
              n.contains('uhd') || n.contains('vega') || n.contains('moviesmod') ||
              n.contains('bolly') || n.contains('desire') || n.contains('katmovie')) return 0;
          if (n.contains('nuvio') || n.contains('torrentio') || n.contains('mediafusion') ||
              n.contains('comet') || n.contains('csx') || n.contains('phisher')) return 1;
          return 2;
        }

        // Only search fallback providers if primary provider returned no streams.
      // Never mix unrelated movies or 18+ vs family catalogs.
      if (resolvedStreams.isEmpty) {
        String normTitle(String raw) => raw
            .toLowerCase()
            .replaceAll(RegExp(r'\(\d{4}\)'), '')
            .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();

        bool isStrictTitleMatch(MultimediaItem candidate, String targetNorm, int? targetYear) {
          final candNorm = normTitle(candidate.title);
          if (candNorm.isEmpty || targetNorm.isEmpty) return false;
          final titleMatches = candNorm == targetNorm ||
              (targetNorm.length >= 6 &&
                  (candNorm.startsWith('$targetNorm ') ||
                      targetNorm.startsWith('$candNorm ')));
          if (!titleMatches) return false;
          if (targetYear != null && candidate.year != null) {
            if ((targetYear - candidate.year!).abs() > 1) return false;
          }
          return true;
        }

        bool isAdultProvider(SkyStreamProvider p) {
          final n = '${p.name} ${p.packageName}'.toLowerCase();
          return n.contains('18') ||
              n.contains('nsfw') ||
              n.contains('adult') ||
              n.contains('xxx') ||
              n.contains('porn') ||
              n.contains('jav') ||
              n.contains('hentai') ||
              n.contains('hanime') ||
              n.contains('erotic') ||
              n.contains('dirty') ||
              n.contains('xtreme');
        }

        final targetNorm = normTitle(item.title);
        final wantAdult = item.isAdult || (primaryProv != null && isAdultProvider(primaryProv));

        final otherProviders = manager
            .getAllProviders()
            .where((p) =>
                p.packageName != primaryProv?.packageName &&
                p.hasSearch &&
                (wantAdult ? isAdultProvider(p) : !isAdultProvider(p)))
            .toList()
          ..sort((a, b) => provPriority(a).compareTo(provPriority(b)));

        final searchPool = otherProviders.take(20).toList();

        for (int i = 0; i < searchPool.length; i += 4) {
          if (isCanceled || !context.mounted) break;
          if (resolvedStreams.length >= 8) break;
          final batch = searchPool.skip(i).take(4).toList();
          await Future.wait(batch.map((p) async {
            try {
              final results = await p
                  .search(item.title)
                  .timeout(const Duration(seconds: 8));
              if (results.isEmpty) return;
              final exactMatches = results
                  .where((r) => isStrictTitleMatch(r, targetNorm, item.year))
                  .toList();
              if (exactMatches.isEmpty) return;
              final match = exactMatches.first;
              var found = await p
                  .loadStreams(match.url)
                  .timeout(const Duration(seconds: 10));
              if (found.isEmpty) {
                final det = await p
                    .getDetails(match.url)
                    .timeout(const Duration(seconds: 8));
                if (det.episodes != null && det.episodes!.isNotEmpty) {
                  found = await p
                      .loadStreams(det.episodes!.first.url)
                      .timeout(const Duration(seconds: 10));
                }
              }
              if (found.isNotEmpty) {
                resolvedStreams.addAll(found);
              }
            } catch (_) {}
          }));
        }
      }

      int streamScore(StreamResult s) {
          final label = '${s.toString()} ${s.url}'.toLowerCase();
          int score = 0;
          if (label.contains('hindi') || label.contains('hin') || label.contains('dual') ||
              label.contains('urdu') || label.contains('bollywood')) {
            score -= 100;
          }
          if (label.contains('1080p') || label.contains('720p')) score -= 25;
          return score;
        }

        resolvedStreams.sort((a, b) => streamScore(a).compareTo(streamScore(b)));
      } catch (_) {
      } finally {
        if (context.mounted && !isCanceled) {
          LoadingDialog.close(dialog);
        }
      }

      if (isCanceled || !context.mounted) return;
    }

    if (_playerAlreadyUp(context)) return;
    return PlayerRoute(
      $extra: PlayerRouteExtra(
        item: item,
        videoUrl: videoUrl,
        episode: episode,
        preloadedStreams: resolvedStreams.isEmpty ? null : resolvedStreams,
      ),
    ).push<void>(context);
  }

  Future<void> _launchExternal(
    BuildContext context,
    String episodeDataUrl,
    MultimediaItem item,
    String playerId,
  ) async {
    // If it's a local file, we can skip stream resolution
    if (AppUtils.isLocalFile(episodeDataUrl)) {
      final stream = StreamResult(url: episodeDataUrl, source: 'Local');
      await _launchStream(context, stream, item, episodeDataUrl, playerId);
      return;
    }

    bool isCanceled = false;
    bool dialogDismissed = false;
    // Its route, not a bare pop, takes it away: an extension's own full-screen
    // screen can still be over it as the links call answers (Phase 7c).
    final dialog = LoadingDialog.open(
      context,
      message: AppLocalizations.of(context)!.resolving,
      onCancel: () {
        isCanceled = true;
        dialogDismissed = true;
      },
    );

    try {
      final manager = _ref.read(extensionManagerProvider.notifier);
      SkyStreamProvider? provider;
      if (item.provider != null) {
        try {
          final val = item.provider!;
          provider = manager.getAllProviders().firstWhere(
            (p) => p.packageName == val || p.name == val,
          );
        } catch (e) {
          if (kDebugMode) debugPrint('PlaybackLauncher.launch: $e');
        }
      }
      provider ??= _ref.read(activeProviderProvider);
      if (provider == null) throw Exception('No active provider');

      final streams = await provider.loadStreams(episodeDataUrl);
      if (isCanceled || !context.mounted) return;

      if (!dialogDismissed) {
        LoadingDialog.close(dialog);
        dialogDismissed = true;
      }

      if (streams.isEmpty) {
        final playerName =
            ExternalPlayerService.instance
                .getPlayerById(playerId)
                ?.displayName ??
            playerId;
        _ref
            .read(notificationServiceProvider)
            .showError(
              AppLocalizations.of(context)!.playerNotDetected(playerName),
              title: playerName,
              icon: Icons.play_circle_outline_rounded,
            );
        unawaited(_openInternal(context, item, episodeDataUrl));
        return;
      }

      if (streams.length == 1) {
        await _launchStream(
          context,
          streams.first,
          item,
          episodeDataUrl,
          playerId,
        );
      } else {
        if (item.url.isNotEmpty) {
          _ref
              .read(detailsControllerProvider(item.url).notifier)
              .setLaunching(false);
        }
        _showSourcePicker(context, streams, item, episodeDataUrl, playerId);
      }
    } on ExtensionScreenEnded {
      // The extension's own full-screen screen (a game) took the Play and
      // left nothing to play: no player, and no fallback to the built-in one,
      // which would ask for the links again and open it twice (Phase 7c's §4).
      if (context.mounted && !isCanceled && !dialogDismissed) {
        LoadingDialog.close(dialog);
      }
    } catch (e) {
      if (!context.mounted) return;
      if (!isCanceled && !dialogDismissed) {
        LoadingDialog.close(dialog);
        dialogDismissed = true;
      }
      _ref
          .read(notificationServiceProvider)
          .showError(
            AppLocalizations.of(context)!
                .usingInternalPlayerError(e.toString()),
            title: 'Playback Fallback',
            icon: Icons.play_circle_outline_rounded,
          );
      unawaited(_openInternal(context, item, episodeDataUrl));
    }
  }

  Future<void> _launchStream(
    BuildContext context,
    StreamResult stream,
    MultimediaItem item,
    String episodeDataUrl,
    String playerId, {
    Episode? episode,
    List<StreamResult> preloadedStreams = const <StreamResult>[],
  }) async {
    final service = ExternalPlayerService.instance;
    final player = service.getPlayerById(playerId);
    final playerName = player?.displayName ?? playerId;

    // A scraped link that only answers to its Referer, User-Agent or Cookie
    // is not guaranteed to survive every hand-off: the desktop CLIs take
    // only what their flags admit, and the Android intent attaches the
    // headers as extras the receiving player may or may not honour. Say
    // what cannot be guaranteed here, before the hand-off — but warn only.
    // The setting names an external player, so that player still gets the
    // attempt; the built-in one takes over only if the launch fails.
    final dropped = player == null
        ? const <String>[]
        : service.unsupportedHeaders(player, stream.headers);
    if (dropped.isNotEmpty) {
      _ref
          .read(notificationServiceProvider)
          .showError(
            AppLocalizations.of(
              context,
            )!.externalPlayerCannotSendHeaders(playerName, dropped.join(', ')),
            title: playerName,
            icon: Icons.play_circle_outline_rounded,
          );
    }

    // Scrapers occasionally emit links padded with whitespace, and the URL
    // is the whole request the other app makes — it goes out trimmed.
    String playUrl = stream.url.trim();
    if (playUrl.startsWith("magnet:") ||
        playUrl.endsWith(".torrent") ||
        (playUrl.startsWith("/") && stream.source.contains("Torrent"))) {
      final torrentUrl = await _ref
          .read(torrentServiceProvider)
          .getStreamUrl(playUrl);
      if (torrentUrl != null) {
        playUrl = torrentUrl;
      }
    }

    final success = await service.launch(
      playUrl,
      headers: stream.headers,
      playerId: playerId,
      title: item.title,
    );

    if (!success && context.mounted) {
      // When the warning above already explained why the hand-off is
      // suspect, a second "not detected" toast would claim a different
      // reason for the same fallback — the silent one is the honest one.
      if (dropped.isEmpty) {
        _ref
            .read(notificationServiceProvider)
            .showError(
              AppLocalizations.of(context)!.playerNotDetected(playerName),
              title: playerName,
              icon: Icons.play_circle_outline_rounded,
            );
      }
      unawaited(
        _openInternal(
          context,
          item,
          episodeDataUrl,
          episode: episode,
          preloadedStreams: preloadedStreams,
        ),
      );
    }
  }

  void _showSourcePicker(
    BuildContext context,
    List<StreamResult> streams,
    MultimediaItem item,
    String episodeDataUrl,
    String playerId,
  ) {
    final playerName =
        ExternalPlayerService.instance.getPlayerById(playerId)?.displayName ??
        playerId;

    showModalBottomSheet<void>(
      context: context,
      // Over the app's bottom bar, as its dialogs are: the app's navigator,
      // not that of a tab the launch came from (Home's Continue Watching).
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.5,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text(
                  AppLocalizations.of(context)!
                      .selectSourceForPlayer(playerName),
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: streams.length,
                  itemBuilder: (context, index) {
                    final stream = streams[index];
                    final label = stream.source != 'Auto'
                        ? stream.source
                        : 'Source ${index + 1}';
                    final host = Uri.tryParse(stream.url)?.host ?? '';

                    return ListTile(
                      leading: const Icon(Icons.play_circle_outline),
                      title: Text(label),
                      subtitle: host.isNotEmpty ? Text(host) : null,
                      onTap: () {
                        Navigator.pop(ctx);
                        _launchStream(
                          context,
                          stream,
                          item,
                          episodeDataUrl,
                          playerId,
                        );
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}
