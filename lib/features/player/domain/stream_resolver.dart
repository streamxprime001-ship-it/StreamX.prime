/// Turning a `PlayerRouteExtra` into something an engine can actually open.
///
/// `PlayerRouteExtra.videoUrl` is not a URL. It is an opaque token handed to
/// the active plugin's `loadStreams()`, and plugins are free to put anything
/// in it — an episode page, a `tmdb:` id, or a JSON array of candidate
/// sources — so it must never be handed to `Uri.parse`.
///
/// Resolution is engine-agnostic: it ends at a [StreamResult] and nothing here
/// knows which engine opens it, so both players share this.
library;

import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart'
    show ProviderListenable;
import 'package:http/http.dart' as http;
import 'package:clock/clock.dart';

import '../../../core/addons/data/addon_own_links.dart';
import '../../../core/addons/data/addon_playback_launcher.dart';
import '../../../core/addons/data/addon_repository.dart';
import '../../../core/addons/data/addon_stream_service.dart';
import '../../../core/addons/models/addon_manifest.dart';
import '../../../core/addons/models/addon_meta.dart' show kAddonItemSource;
import '../../../core/domain/entity/multimedia_item.dart';
import '../../../core/extensions/base_provider.dart';
import '../../../core/extensions/extension_manager.dart';
import '../../../core/extensions/providers.dart';
import '../../../core/storage/history_repository.dart';
import '../../../core/network/http_defaults.dart';
import '../../../core/network/clearance/clearance.dart';
import '../../../core/network/probe_answer.dart';
import '../../../core/utils/app_utils.dart';
import '../../../core/utils/stream_quality_sorter.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../library/presentation/history_provider.dart';
import 'source_check.dart';
import '../../settings/presentation/player_settings_provider.dart';

/// Just enough of Riverpod to read providers. Both `Ref.read` and
/// `WidgetRef.read` satisfy this, so the resolver can be called from a
/// Notifier or straight from a widget without caring which it got.
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

/// A resolved, ordered candidate list plus the one to open first.
class ResolvedPlayback {
  const ResolvedPlayback({
    required this.streams,
    required this.index,
    this.qualityFilteredFallback = false,
  });

  /// Quality-filtered and sorted, best first. Never empty.
  final List<StreamResult> streams;

  /// Index into [streams] of the stream to play. Later indices are the
  /// failover order.
  final int index;

  /// The quality filter matched nothing and was dropped, so [streams] is
  /// unfiltered. Callers may want to say so.
  final bool qualityFilteredFallback;

  StreamResult get selected => streams[index];
}

/// The identity a stream must present on the network.
///
/// Shared so that every request about one stream looks like the same client.
/// A CDN that ties a signed URL to the requesting agent will 403 if the probe,
/// the licence fetch and the engine disagree — and libVLC's own default
/// User-Agent is rejected outright by many of them.
///
/// A stream on a site holding a bot-check clearance carries it: the site's
/// cookies, and the agent they hold under unless the plugin set its own.
Map<String, String> playbackHeaders(StreamResult stream) {
  var headers = <String, String>{...?stream.headers};
  final uri = Uri.tryParse(stream.url);
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    headers = Clearance.instance.withClearance(uri, headers);
  }
  final hasUserAgent = headers.keys.any((k) => k.toLowerCase() == 'user-agent');
  if (!hasUserAgent) headers['User-Agent'] = kDefaultBrowserUserAgent;
  return headers;
}

/// Turns a resolved candidate into a URL an engine can actually open.
///
/// Only torrents need work: the torrent service downloads and seeds a
/// `magnet:` link or a `.torrent`, then serves it over loopback HTTP, and the
/// engine plays that. The loopback hop means no headers are involved.
///
/// Returns null when the torrent could not be prepared, which the caller
/// should surface rather than pass to the engine.
Future<String?> playableUrlFor({
  required ProviderReader read,
  required StreamResult stream,
}) async {
  if (isTorrentSource(stream)) {
    return read(torrentServiceProvider).getStreamUrl(stream.url);
  }
  return AppUtils.normalizeUrl(stream.url);
}

/// Whether this candidate has to go through the torrent service first.
///
/// The path check is deliberately narrowed by [StreamResult.source]: a bare
/// absolute path is normally a local file, and only a torrent-sourced one is a
/// seeded file the service already knows about.
bool isTorrentSource(StreamResult stream) =>
    stream.url.startsWith('magnet:') ||
    stream.url.endsWith('.torrent') ||
    (stream.url.startsWith('/') && stream.source.contains('Torrent'));

/// A URL that names itself as on-demand. Vetoes [_liveUrlShapes], because those
/// are guesses and this is the source saying what it is: Xtream Codes serves
/// VOD from `/movie/` and `/series/`, and Wowza's on-demand HLS lives under
/// `/vod/` while still being cut into `chunklist_*.m3u8` files.
final RegExp _vodMarkers = RegExp(r'/(vod|movies?|series)/');

/// URL shapes that in practice only IPTV and live packagers produce.
///
/// Deliberately narrower than "ends in .m3u8" — a VOD HLS ladder is also
/// `.m3u8`, and calling those live would kill seeking and resume across a large
/// slice of ordinary content. So: the path segments IPTV portals mount channels
/// under, the two live-edge playlist names (`stream.m3u8` from most origins,
/// `chunklist` from Wowza), and the Xtream Codes query that asks for a channel
/// list rather than a file.
final RegExp _liveUrlShapes = RegExp(
  r'/live/|/iptv/|stream\.m3u8|chunklist|(type|output)=m3u8',
);

/// Whether this source should be treated as live.
///
/// The item's own content type wins, then the URL scheme, then the URL's
/// shape. Torrents and local files are always VOD however they are labelled.
/// Decided from data both engines can see rather than from an engine report,
/// because liveness changes buffering, seeking, progress writing and what
/// end-of-media means.
///
/// The URL-shape pass matters because plugins routinely hand back an IPTV feed
/// typed as `movie`. Without it that stream gets VOD caching instead of
/// `:live-caching`, writes progress against a duration that means nothing, and
/// on a drop takes the end-of-media branch instead of reconnecting.
bool isLiveSource(MultimediaItem item, String url) {
  if (url.isEmpty) return item.contentType == MultimediaContentType.livestream;
  final lower = url.toLowerCase();
  if (lower.startsWith('magnet:') ||
      lower.endsWith('.torrent') ||
      lower.startsWith('/')) {
    return false;
  }
  if (item.contentType == MultimediaContentType.livestream) return true;
  if (lower.startsWith('rtmp://') ||
      lower.startsWith('rtsp://') ||
      lower.startsWith('mms://') ||
      lower.startsWith('udp://') ||
      lower.startsWith('rtp://')) {
    return true;
  }
  if (_vodMarkers.hasMatch(lower)) return false;
  return _liveUrlShapes.hasMatch(lower);
}

/// Why resolution gave up, as a code the UI can localize.
///
/// Resolution runs with no BuildContext, so it names the failure and
/// [describeStreamFailure] renders it.
enum StreamResolutionFailure {
  noProvider,
  nothingToPlay,
  loadFailed,
  cancelled,
  noStreams,

  /// An extension's own full-screen screen took the Play and left nothing to
  /// play: the player leaves quietly, with nothing to say.
  extensionScreen,
}

/// Resolution failed in a way worth showing the user.
class StreamResolutionException implements Exception {
  const StreamResolutionException(this.failure, {this.detail});

  final StreamResolutionFailure failure;

  /// The underlying error text, when there is one worth passing on.
  final String? detail;

  /// The developer-facing form, for logs and `toString()`. Derived from
  /// [failure] so a diagnostic can never describe a different failure from the
  /// one the viewer is shown. English on purpose; [describeStreamFailure] is
  /// what the viewer sees.
  String get message => switch (failure) {
    StreamResolutionFailure.noProvider => 'No provider selected.',
    StreamResolutionFailure.nothingToPlay => 'Nothing to play.',
    StreamResolutionFailure.loadFailed => 'Could not load sources: $detail',
    StreamResolutionFailure.cancelled => 'Cancelled.',
    StreamResolutionFailure.noStreams => 'No streams found.',
    StreamResolutionFailure.extensionScreen => 'The extension showed its own screen.',
  };

  @override
  String toString() => message;
}

/// The viewer-facing wording for a failed resolution.
String describeStreamFailure(
  AppLocalizations l10n,
  StreamResolutionException failure,
) => switch (failure.failure) {
  StreamResolutionFailure.noProvider => l10n.playerNoProviderSelected,
  StreamResolutionFailure.nothingToPlay => l10n.playerNothingToPlay,
  StreamResolutionFailure.loadFailed => l10n.playerCouldNotLoadSources(
    failure.detail ?? '',
  ),
  StreamResolutionFailure.cancelled => l10n.playerResolutionCancelled,
  StreamResolutionFailure.noStreams => l10n.playerNoStreamsFound,
  // Never shown: the player leaves.
  StreamResolutionFailure.extensionScreen => l10n.playerNothingToPlay,
};

/// Where one candidate's health probe has got to.
///
/// [trying] is reported when the probe is dispatched rather than when it
/// answers, because the probes run as a parallel race.
enum ProbeOutcome {
  trying,

  /// It answered with something to play, and nothing says it cannot be
  /// sought in.
  healthy,

  /// It answered with something to play, from a server that ignores byte
  /// ranges: it plays, but only from its start, so it cannot be sought in and
  /// a resume starts it over. Google's video-downloads host is one.
  unseekable,

  /// No answer, or a refusal.
  unhealthy,

  /// It answered with a web page - a link generator, a login, a missing-file
  /// page served with a 200 - rather than anything to play.
  notVideo,
}

extension ProbeOutcomeReach on ProbeOutcome {
  /// Whether the check got an answer a player can open, seekable or not.
  bool get reached =>
      this == ProbeOutcome.healthy || this == ProbeOutcome.unseekable;
}

/// Resolves [videoUrl] for [item] into playable streams.
///
/// [preloadedStreams] short-circuits the plugin call, for callers that have
/// already aggregated sources across plugins. It is taken as given — neither
/// re-sorted, re-filtered nor overridden by watch history — so its first entry
/// is what opens.
///
/// [probeCandidates] is how many candidates are health-checked at once, in
/// priority order, with a dead one's place going to the next in line until a
/// healthy one is known - so a dead link fails over before the engine spins on
/// a connect timeout. Pass 0 to skip probing. [probeBudget] caps how long that
/// may take before playback starts on the best found so far.
///
/// [onCandidates] fires as soon as the ordered list exists; indices in every
/// later report and in [ResolvedPlayback] are indices into that list.
/// [onProbe] fires for each candidate as it is dispatched and again as it
/// settles. Neither changes what is resolved.
///
/// Completing [pick] with an index into that list ends the race on exactly
/// that candidate: the viewer chose it from the source list while the check
/// was running, and the probes do not overrule them. Distinct from
/// [isCancelled], which abandons resolution altogether. Completing [abandon]
/// ends a check still running, for a caller that has stopped waiting - the
/// screen closing - so nothing it armed outlives it.
Future<ResolvedPlayback> resolvePlayback({
  required ProviderReader read,
  required MultimediaItem item,
  required String videoUrl,
  List<StreamResult>? preloadedStreams,
  int probeCandidates = 6,
  Duration probeBudget = kProbeBudget,
  bool Function()? isCancelled,
  void Function(List<StreamResult> streams)? onCandidates,
  void Function(int index, ProbeOutcome outcome)? onProbe,
  Future<int>? pick,
  Future<void>? abandon,
}) async {
  final direct = _directStream(item, videoUrl);
  if (direct != null) {
    final streams = [direct];
    onCandidates?.call(streams);
    return ResolvedPlayback(streams: streams, index: 0);
  }

  final preloaded = preloadedStreams ?? const <StreamResult>[];
  // A Stremio item's links come from the add-on it came from (Stremio direct
  // play) - for an episode after the first too - never from a plugin.
    final addon = _addonOf(read, item);
    final provider = _resolveProvider(read, item);
    final allInstalledProviders = read(extensionManagerProvider.notifier).getAllProviders();
    if (provider == null && addon == null && preloaded.isEmpty && allInstalledProviders.isEmpty) {
      throw const StreamResolutionException(StreamResolutionFailure.noProvider);
    }
    if (videoUrl.isEmpty && preloaded.isEmpty && item.title.trim().isEmpty) {
      throw const StreamResolutionException(
        StreamResolutionFailure.nothingToPlay,
      );
    }

    String extractYear(String s) {
      final m = RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(s);
      return m?.group(1) ?? '';
    }

    String cleanMovieTitle(String s) {
      var out = s
          .replaceAll(RegExp(r'\[[^\]]*\]'), ' ')
          .replaceAll(RegExp(r'\([^)]*\)'), ' ');
      out = out.replaceAll(
        RegExp(
          r'\b(dual\s*audio|multi\s*audio|hindi\s*dubbed|hindi|urdu|english|tamil|telugu|malayalam|kannada|punjabi|bengali|org|original|2160p|1080p|720p|480p|360p|4k|uhd|hdrip|web[\s-]?dl|webrip|bluray|brrip|dvdrip|camrip|hdcam|predvd|x264|x265|hevc|10bit|aac|dd5\.1|esubs?|msubs?|full\s*movie|season\s*\d+|episode\s*\d+|ep\s*\d+|s\d+e\d+|s\d+)\b.*$',
          caseSensitive: false,
        ),
        ' ',
      );
      out = out.replaceAll(RegExp(r'\b(19\d{2}|20\d{2})\b.*$'), ' ');
      return out.replaceAll(RegExp(r'\s+'), ' ').trim();
    }

    String normTitle(String s) {
      return cleanMovieTitle(s)
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF\u0900-\u097F]+'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
    }

    bool isSeriesItem(MultimediaItem m) {
      final ct = m.contentType.name.toLowerCase();
      return ct.contains('series') ||
          ct.contains('tv') ||
          ct.contains('anime') ||
          ct.contains('cartoon') ||
          ct.contains('show') ||
          (m.episodes != null && m.episodes!.isNotEmpty);
    }

    final wantSeries = isSeriesItem(item);

    bool isStrictMatch(MultimediaItem cand, String targetClean, String targetYear, bool isAdult) {
      if (!isAdult && wantSeries != isSeriesItem(cand)) {
        return false;
      }
      final normCand = normTitle(cand.title);
      final normTarg = normTitle(targetClean);
      if (normCand.isEmpty || normTarg.isEmpty) return false;
      final candYear = (cand.year != null && cand.year! > 1900) ? '${cand.year}' : extractYear(cand.title);
      if (targetYear.isNotEmpty && candYear.isNotEmpty && targetYear != candYear) {
        return false;
      }
      if (normCand == normTarg) return true;
      if (isAdult) {
        final tWords = normTarg.split(' ').where((w) => w.length >= 3).toSet();
        if (tWords.isEmpty) return false;
        final cWords = normCand.split(' ').toSet();
        final hits = tWords.where(cWords.contains).length;
        return hits * 100 >= tWords.length * 70;
      }
      return false;
    }

    bool isJunkOrTrailer(StreamResult s) {
      final u = s.url.toLowerCase();
      final p = '${s.providerName} ${s.source}'.toLowerCase();
      return u.contains('youtube.com') ||
          u.contains('youtu.be') ||
          u.contains('googlevideo.com') ||
          p.contains('youtube') ||
          u.contains('letterboxd.com') ||
        p.contains('discussio') ||
        p.contains('3xchina') ||
        p.contains('allmovieland');
    }

    bool isP2PTorrent(StreamResult s) {
      final u = s.url.toLowerCase();
      final src = '${s.source} ${s.providerName}'.toLowerCase();
      return u.startsWith('magnet:') || u.contains('.torrent') || src.contains('torrent');
    }

    int streamPriority(StreamResult s) {
      final label = '${s.providerName} ${s.quality} ${s.source} ${s.url}'.toLowerCase();
      int pts = 0;
      if (isJunkOrTrailer(s)) return -2000;
      final isUncachedTorrent = (label.contains('torrentio') || label.contains('comet') ||
        label.contains('jacketio') || label.contains('mediafusion') || label.contains('annatar')) &&
        !label.contains('[rd+]') && !label.contains('[ad+]') &&
        !label.contains('[pm+]') && !label.contains('[tb+]');
    if (isP2PTorrent(s)) {
      pts -= 600;
    } else if (isUncachedTorrent) {
      pts -= 450;
    } else {
      pts += 500;
    }
    if (RegExp(r'\b(hindi|hin|urdu|dual|multi|dubbed)\b').hasMatch(label)) {
      pts += 600;
    }
    if (label.contains('bolly') || label.contains('moviesmod') || label.contains('uhdmovies') ||
        label.contains('katmovie') || label.contains('nuvio') || label.contains('multimovies') ||
        label.contains('mkvcinemas') || label.contains('skymovies') || label.contains('dotmovies') ||
        label.contains('desiremovies') || label.contains('netmirror')) {
      pts += 480;
    }
      if (label.contains('4khdhub') || label.contains('hdhub') || label.contains('9kmovies') ||
          label.contains('vega') || label.contains('moviesdrive') || label.contains('hind') ||
          label.contains('likdev')) {
        pts += 420;
      }
      if (label.contains('2160p') || label.contains('4k')) {
        pts += 30;
      } else if (label.contains('1080p')) {
        pts += 65;
      } else if (label.contains('720p')) {
        pts += 25;
      } else if (label.contains('480p')) {
        pts += 10;
      }
      final _szMatch = RegExp(r'\b(\d+(?:\.\d+)?)\s*(gb|gib|mb|mib)\b').firstMatch(label);
    if (_szMatch != null) {
      final _v = double.tryParse(_szMatch.group(1)!) ?? 0;
      final _u = _szMatch.group(2)!;
      final _gb = (_u == 'mb' || _u == 'mib') ? (_v / 1024.0) : _v;
      if (_gb >= 0.15 && _gb <= 3.2) pts += 220;
      else if (_gb > 3.2 && _gb <= 8.0) pts += 40;
      else if (_gb > 12.0 && _gb <= 25.0) pts -= 200;
      else if (_gb > 25.0) pts -= 550;
    }
    return pts;
    }

    var effectiveVideoUrl = videoUrl;
    if (wantSeries && item.episodes != null && item.episodes!.isNotEmpty) {
      if (effectiveVideoUrl.isEmpty || effectiveVideoUrl == item.url) {
        effectiveVideoUrl = item.episodes!.first.url;
      }
    }

    final handPicked = preloaded.isNotEmpty;
    final ranked = handPicked || addon != null;
    final pool = <StreamResult>[];

    if (handPicked) {
      pool.addAll(preloaded);
    } else {
      bool isAdultTag(String text) {
        final t = text.toLowerCase();
        return t.contains('18+') || t.contains('nsfw') || t.contains('adult') ||
            t.contains('xxx') || t.contains('porn') || t.contains('hentai') ||
            t.contains('hanime') || t.contains('xtreme') || t.contains('nude') ||
            t.contains('erotic') || t.contains('jav') || t.contains('xvideos') ||
            t.contains('pornhub') || t.contains('xnxx') || t.contains('redtube') ||
            t.contains('youporn') || t.contains('brazzers') || t.contains('gizli') ||
            t.contains('dirty') || t.contains('rowdycado') || t.contains('3xchina') ||
            t.contains('missav') || t.contains('spankbang') || t.contains('xhamster') ||
            t.contains('eporner') || t.contains('porntrex') || t.contains('hqporner') ||
            t.contains('beeg') || t.contains('tnaflix') || t.contains('txxx') ||
            t.contains('vjav') || t.contains('supjav') || t.contains('javhd') ||
            t.contains('netflav') || t.contains('avple') || t.contains('85po') ||
            t.contains('91porn') || t.contains('madou') || t.contains('njav') ||
            t.contains('jable') || t.contains('ullu') || t.contains('altbalaji') ||
            t.contains('kooku') || t.contains('primeplay') || t.contains('voovi');
      }

      final tag = '${provider?.name ?? ''} ${provider?.packageName ?? ''} ${item.provider ?? ''} ${item.addonUrl ?? ''} ${item.title}';
      final isAdultItem = isAdultTag(tag);
      final targetYear = (item.year != null && item.year! > 1900) ? '${item.year}' : extractYear(item.title);
      final cleanQuery = cleanMovieTitle(item.title);
      final matchedEp = item.episodes?.firstWhereOrNull((e) => e.url == effectiveVideoUrl);
      final targetSeason = matchedEp?.season ?? (wantSeries ? 1 : null);
      final targetEp = matchedEp?.episode ?? (wantSeries ? 1 : null);

      final tasks = <Future<void>>[];

      var _sxRaceDone = false;
      final _sxFastDone = Completer<void>();
      Timer? _sxGraceTimer;
      // Engine 1: Primary provider (skip broken AllMovieLand)
      if (addon != null) {
        tasks.add(() async {
          try {
            final res = await _addonStreams(read, addon, item, effectiveVideoUrl)
                .timeout(const Duration(seconds: 4));
            {
          final _vf = res.where((s) => !isJunkOrTrailer(s)).toList();
          if (!_sxRaceDone && _vf.isNotEmpty) {
            pool.addAll(_vf);
            _sxGraceTimer ??= Timer(const Duration(milliseconds: 1500), () {
              if (!_sxFastDone.isCompleted) _sxFastDone.complete();
            });
          }
        }
          } catch (_) {}
        }());
      } else if (provider != null && effectiveVideoUrl.isNotEmpty && !provider.name.toLowerCase().contains('allmovieland') && !provider.name.toLowerCase().contains('3xchina')) {
        tasks.add(() async {
          try {
            var res = await provider.loadStreams(effectiveVideoUrl)
                .timeout(const Duration(seconds: 4));
            if (res.isEmpty && wantSeries) {
              final det = await provider.getDetails(item.url).timeout(const Duration(seconds: 4));
              if (det.episodes != null && det.episodes!.isNotEmpty) {
                final epItem = det.episodes!.firstWhereOrNull(
                      (e) => e.episode == targetEp && (targetSeason == null || e.season == targetSeason),
                    ) ??
                    det.episodes!.first;
                res = await provider.loadStreams(epItem.url).timeout(const Duration(seconds: 4));
              }
            }
            {
          final _vf = res.where((s) => !isJunkOrTrailer(s)).toList();
          if (!_sxRaceDone && _vf.isNotEmpty) {
            pool.addAll(_vf);
            _sxGraceTimer ??= Timer(const Duration(milliseconds: 1500), () {
              if (!_sxFastDone.isCompleted) _sxFastDone.complete();
            });
          }
        }
          } catch (_) {}
        }());
      }

      // Engine 2: All installed Stremio Add-ons (4K HDHub4u, Torrentio, etc.) for non-adult
      if (!isAdultItem) {
        final installedAddons = read(addonRepositoryProvider).addons.where((a) => a.manifestUrl != addon?.manifestUrl);
        for (final stAddon in installedAddons) {
          final aName = '${(stAddon.manifest?.name ?? '')} ${stAddon.manifestUrl}'.toLowerCase();
          if (isAdultTag(aName) || aName.contains('cinemeta') || aName.contains('opensubtitles') || aName.contains('discussio') || aName.contains('letterboxd')) continue;
          tasks.add(() async {
            try {
              final res = await _addonStreams(read, stAddon, item, effectiveVideoUrl)
                  .timeout(const Duration(seconds: 4));
              {
          final _vf = res.where((s) => !isJunkOrTrailer(s)).toList();
          if (!_sxRaceDone && _vf.isNotEmpty) {
            pool.addAll(_vf);
            _sxGraceTimer ??= Timer(const Duration(milliseconds: 1500), () {
              if (!_sxFastDone.isCompleted) _sxFastDone.complete();
            });
          }
        }
            } catch (_) {}
          }());
        }
      }

      // Engine 3 & 4: Top installed CloudStream / Nuvio / WebStreamr providers
      int provRank(SkyStreamProvider p) {
        final n = '${p.name} ${p.packageName}'.toLowerCase();
        if (isAdultItem) return isAdultTag(n) ? 0 : 9;
        if (n.contains('4khd') || n.contains('hdhub') || n.contains('9kmovies') ||
            n.contains('vega') || n.contains('moviesdrive') || n.contains('hind') ||
            n.contains('likdev') || n.contains('hexat') || n.contains('cnc') ||
            n.contains('phisher') || n.contains('csx')) return 0;
        if (n.contains('nuvio') || n.contains('webstreamr') || n.contains('moviebox')) return -1;
        return 2;
      }

      final candidates = allInstalledProviders
          .where((p) =>
              p.packageName != provider?.packageName &&
              !p.name.toLowerCase().contains('allmovieland') &&
              (isAdultItem ? isAdultTag('${p.name} ${p.packageName}') : !isAdultTag('${p.name} ${p.packageName}')))
          .toList()
        ..sort((a, b) => provRank(a).compareTo(provRank(b)));

      if (cleanQuery.length >= 2 && candidates.isNotEmpty) {
        for (final p in candidates.take(isAdultItem ? 12 : 10)) {
          tasks.add(() async {
            try {
              final results = await p.search(cleanQuery).timeout(const Duration(seconds: 3));
              if (results.isEmpty) return;
              MultimediaItem? match;
              for (final r in results) {
                if (isStrictMatch(r, cleanQuery, targetYear, isAdultItem)) {
                  match = r;
                  break;
                }
              }
              if (match == null) return;
              var streams = await p.loadStreams(match.url).timeout(const Duration(seconds: 4));
              if (streams.isEmpty || wantSeries) {
                final det = await p.getDetails(match.url).timeout(const Duration(seconds: 3));
                if (det.episodes != null && det.episodes!.isNotEmpty) {
                  final epItem = det.episodes!.firstWhereOrNull(
                        (e) => e.episode == targetEp && (targetSeason == null || e.season == targetSeason),
                      ) ??
                      det.episodes!.first;
                  streams = await p.loadStreams(epItem.url).timeout(const Duration(seconds: 3));
                }
              }
              final _validFound = streams.where((s) => !isJunkOrTrailer(s)).toList();
            if (!_sxRaceDone && _validFound.isNotEmpty) {
              pool.addAll(_validFound);
              _sxGraceTimer ??= Timer(const Duration(milliseconds: 1500), () {
                if (!_sxFastDone.isCompleted) _sxFastDone.complete();
              });
            }
            } catch (_) {}
          }());
        }
      }

      if (tasks.isNotEmpty) {
      await Future.any<void>([
        Future.wait(tasks).then<void>((_) {}, onError: (_) {}),
        _sxFastDone.future,
        Future<void>.delayed(const Duration(seconds: 6)),
      ]);
    }
    _sxRaceDone = true;
    _sxGraceTimer?.cancel();
    }

    final seenUrls = <String>{};
    var raw = <StreamResult>[];
    for (final s in pool) {
      if (isJunkOrTrailer(s)) continue;
      if (seenUrls.add(s.url)) {
        raw.add(s);
      }
    }
    if (raw.isNotEmpty) {
      raw.sort((a, b) => streamPriority(b).compareTo(streamPriority(a)));
    }
  if (isCancelled?.call() ?? false) {
    throw const StreamResolutionException(StreamResolutionFailure.cancelled);
  }
  if (raw.isEmpty) {
    throw const StreamResolutionException(StreamResolutionFailure.noStreams);
  }

  // Ranking that list again opens a source nobody picked, and a filter can
  // drop the picked one out of it altogether.
  var didFallback = false;
  final settings = await _playerSettings(read);
  final streams = ranked || settings == null
      ? raw
      : await _byQuality(raw, settings, (v) => didFallback = v);
  if (streams.isEmpty) {
    throw const StreamResolutionException(StreamResolutionFailure.noStreams);
  }
  onCandidates?.call(streams);

  final saved = ranked ? 0 : _savedStreamIndex(read, item, streams);
  final index = probeCandidates <= 1
      ? saved
      : await _firstHealthyStream(
          streams,
          startIndex: saved,
          limit: probeCandidates,
          budget: probeBudget,
          isCancelled: isCancelled,
          onProbe: onProbe,
          pick: pick,
          abandon: abandon,
        );

  return ResolvedPlayback(
    streams: streams,
    index: index,
    qualityFilteredFallback: didFallback,
  );
}

/// Local files, remote casts and torrents are already playable and never go
/// through a plugin.
StreamResult? _directStream(MultimediaItem item, String videoUrl) {
  final isTorrent =
      item.provider == 'Torrent' ||
      videoUrl.startsWith('magnet:') ||
      videoUrl.endsWith('.torrent');
  final isDirect =
      item.provider == 'Remote' ||
      item.provider == 'Local' ||
      AppUtils.isLocalFile(videoUrl);

  if (!isTorrent && !isDirect) return null;
  return StreamResult(
    url: videoUrl,
    source: isTorrent ? 'Torrent' : 'Video',
    providerName: item.provider ?? 'Local',
    headers: const {},
  );
}

/// The plugin [resolvePlayback] would ask for [item]'s streams, or null when
/// it would ask none: a local file, a torrent or a direct link plays as it is.
///
/// For saying who is being waited on. Resolution itself does not go through
/// this, but it answers from the same two functions, so the two cannot name
/// different plugins.
SkyStreamProvider? pluginFor(
  ProviderReader read,
  MultimediaItem item,
  String videoUrl,
) {
  if (_directStream(item, videoUrl) != null) return null;
  return _resolveProvider(read, item);
}

SkyStreamProvider? _resolveProvider(ProviderReader read, MultimediaItem item) {
  // A Stremio item has no plugin behind it, and the active one knows nothing
  // of its ids: asked anyway, it answered with another title's links.
  if (item.source == kAddonItemSource) return null;
  final active = read(activeProviderProvider);
  final wanted = item.provider;
  if (wanted != null) {
    final match = read(extensionManagerProvider.notifier)
        .getAllProviders()
        .firstWhereOrNull((p) => p.packageName == wanted || p.name == wanted);
    if (match != null) return match;
  }
  return active;
}

/// The install a Stremio item's links come from - the one whose link is
/// playing, else the one that described it - while it is installed and on;
/// null for anything else.
ManagedAddon? _addonOf(ProviderReader read, MultimediaItem item) {
  final url = item.streamAddonUrl ?? item.addonUrl;
  if (item.source != kAddonItemSource || url == null) return null;
  return read(addonRepositoryProvider).enabled
      .firstWhereOrNull((a) => a.manifestUrl == url);
}

/// [videoUrl]'s links from [addon], best first: an episode by its own id and
/// numbers, a movie by the item's, asked as the type the add-on published and
/// the way the page's Play button asks; the top one through debrid when it is
/// a torrent and debrid is set up.
final Map<String, String> _imdbLookupCache = <String, String>{};
final Map<String, Future<String?>> _imdbLookupInFlight = <String, Future<String?>>{};

String _stripTitleNoise(String raw) {
  final s = raw
      .replaceAll(RegExp(r'\[[^\]]*\]|\([^)]*\)'), ' ')
      .replaceAll(
        RegExp(
          r'\b(19\d{2}|20\d{2}|hindi|urdu|english|tamil|telugu|punjabi|dual\s*audio|multi\s*audio|org|uncut|dubbed|subbed|esubs|hdrip|web-?dl|webrip|bluray|brrip|dvdrip|hdts|camrip|predvd|1080p|720p|480p|360p|4k|2160p|hevc|x264|x265|10bit|season\s*\d+|s\d+e\d+|ep?\s*\d+|full\s*movie|series)\b.*$',
          caseSensitive: false,
        ),
        ' ',
      )
      .replaceAll(RegExp(r'[|:/\\–—-]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return s.isEmpty ? raw.trim() : s;
}

Future<String?> _lookupImdbId(String rawTitle, bool isSeries) async {
  final clean = _stripTitleNoise(rawTitle);
  if (clean.length < 2) return null;
  final kind = isSeries ? 'series' : 'movie';
  final key = '$kind:${clean.toLowerCase()}';
  if (_imdbLookupCache.containsKey(key)) {
    final cached = _imdbLookupCache[key]!;
    return cached.isEmpty ? null : cached;
  }
  final existing = _imdbLookupInFlight[key];
  if (existing != null) return existing;

  final future = () async {
    try {
      final uri = Uri.parse(
        'https://v3-cinemeta.strem.io/catalog/$kind/top/search=${Uri.encodeComponent(clean)}.json',
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 3));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map && decoded['metas'] is List) {
          for (final m in (decoded['metas'] as List)) {
            if (m is Map) {
              final id = (m['imdb_id'] ?? m['id'] ?? '').toString().trim();
              if (id.startsWith('tt')) {
                _imdbLookupCache[key] = id;
                return id;
              }
            }
          }
        }
      }
    } catch (_) {}
    _imdbLookupCache[key] = '';
    return null;
  }();

  _imdbLookupInFlight[key] = future;
  try {
    return await future;
  } finally {
    _imdbLookupInFlight.remove(key);
  }
}

Future<List<StreamResult>> _addonStreams(
  ProviderReader read,
  ManagedAddon addon,
  MultimediaItem item,
  String videoUrl,
) async {
  final episode = item.episodes?.firstWhereOrNull((e) => e.url == videoUrl);
  final reqType =
      item.addonType ??
      (item.contentType == MultimediaContentType.movie ? 'movie' : 'series');
  final isSeriesReq = reqType == 'series';
  String? resolvedImdb = item.imdbId;
  if (resolvedImdb == null &&
      item.tmdbId == null &&
      !item.url.startsWith('tt') &&
      !item.url.startsWith('tmdb:')) {
    resolvedImdb = await _lookupImdbId(item.title, isSeriesReq);
  }
  final effectiveContentId = resolvedImdb ?? item.url;
  final effectiveVideoId = (resolvedImdb != null && isSeriesReq)
      ? '$resolvedImdb:${episode?.season ?? 1}:${episode?.episode ?? 1}'
      : (episode == null ? null : videoUrl);
  final request = AddonStreamRequest(
    type: reqType,
    contentId: effectiveContentId,
    videoId: effectiveVideoId,
    season: episode?.season,
    episode: episode?.episode,
    imdbId: item.imdbId ?? resolvedImdb,
    tmdbId: item.tmdbId,
    title: _stripTitleNoise(item.title),
    year: item.year,
  );
  // The player is open: someone is waiting, so a check that wants a click
  // may show its sheet.
  final links = await ownPlayableLinks(
    read(addonStreamServiceProvider),
    addon,
    request,
    personWaiting: true,
  );
  if (links.isEmpty) return const <StreamResult>[];
  final top = await viaDebrid(read, links.first);
  return read(addonStreamConverterProvider)
      .toStreamResults(links, selected: top);
}

/// Settings can still be loading when playback starts. Silently skipping the
/// quality preference for that window would make the chosen source depend on
/// how warm the cache was, so wait for it instead.
Future<PlayerSettings?> _playerSettings(ProviderReader read) async {
  final snapshot = read(playerSettingsProvider);
  final data = snapshot.asData;
  if (data != null) return data.value;
  try {
    return await read(playerSettingsProvider.future);
  } catch (_) {
    return null;
  }
}

/// Metered link → mobileQuality, unmetered → wifiQuality. If the filter leaves
/// nothing it is dropped rather than failing playback, and [onFallback] reports
/// that.
///
/// Asked once, when playback is resolved, and deliberately not re-asked on a
/// handover: the candidate order is also what failover walks, and the walk
/// records which indices it has tried, so re-sorting mid-session would make
/// that record point at different sources. A viewer who leaves Wi-Fi keeps the
/// rendition they are watching until something else reopens the media, which
/// is the same answer every other player gives.
Future<List<StreamResult>> _byQuality(
  List<StreamResult> streams,
  PlayerSettings settings,
  void Function(bool) onFallback,
) async {
  final preference = await qualityPreferenceInForce(settings);
  final filtered = filterStreamsByQuality(
    streams,
    preference,
    settings.qualityFilterMode,
    onFallback: onFallback,
  );
  return sortStreamsByQuality(filtered, preference);
}

/// The source the user last watched this title on, so switching episodes keeps
/// the working provider instead of re-picking from scratch.
int _savedStreamIndex(
  ProviderReader read,
  MultimediaItem item,
  List<StreamResult> streams,
) {
  try {
    final isSeries =
        item.contentType == MultimediaContentType.series ||
        item.contentType == MultimediaContentType.anime;

    String? lastUrl;
    if (isSeries) {
      lastUrl = read(historyRepositoryProvider).getLastStreamUrl(item.url);
    }
    lastUrl ??= read(watchHistoryProvider)
        .firstWhereOrNull((h) => h.item.url == item.url)
        ?.lastStreamUrl;

    if (lastUrl != null) {
      final found = streams.indexWhere((s) => s.url == lastUrl);
      if (found != -1) return found;
    }
  } catch (e) {
    if (kDebugMode) debugPrint('resolvePlayback: saved stream lookup: $e');
  }
  return 0;
}

/// How long the rolling check may run before playback starts regardless: on
/// the best candidate it has found, or the preferred one when it has found
/// none. Fifty dead links at up to six seconds a batch is minutes of spinner.
const Duration kProbeBudget = Duration(seconds: 2);

/// Checks candidates in priority order, [limit] at a time, and resolves as
/// soon as the highest-priority healthy one is known - with [0,1,2], a
/// healthy 0 returns immediately rather than waiting on 1 and 2.
///
/// Rolling: a candidate found dead hands its place to the next unchecked one
/// in line, so the check keeps [limit] going until something answers - and
/// carries on doing so after it has answered, in the background, for the ones
/// still out: the source list shows every slot filled rather than a dead one
/// left where it fell. It used to look at the top three and stop, which left
/// a dead one among them unreplaced and, with all three dead, opened the
/// first of them anyway. Completing the caller's `abandon` stops it.
///
/// Falls back to [startIndex] if every candidate fails, so a wrong probe never
/// blocks playback outright, and to the best found so far once [budget] runs
/// out.
Future<int> _firstHealthyStream(
  List<StreamResult> streams, {
  required int startIndex,
  required int limit,
  required Duration budget,
  bool Function()? isCancelled,
  void Function(int index, ProbeOutcome outcome)? onProbe,
  Future<int>? pick,
  Future<void>? abandon,
}) async {
  if (streams.isEmpty) return 0;
  final start = startIndex.clamp(0, streams.length - 1);

  // Every candidate, in priority order: the preferred one, then the rest of
  // the ring after it.
  final order = <int>[
    for (var i = 0; i < streams.length; i++) (start + i) % streams.length,
  ];
  if (order.length <= 1) return start;

  final completer = Completer<int>();
  final results = <int, bool>{};
  var dispatched = 0;
  var abandoned = false;
  Timer? deadline;

  /// Ends the check on [index]. The deadline goes in the same breath, not
  /// after the caller wakes: a probe answering as the screen closes would
  /// otherwise leave it armed for up to [budget] behind a dead screen.
  void finish(int index) {
    if (completer.isCompleted) return;
    deadline?.cancel();
    completer.complete(index);
  }

  /// The best answer the check has actually produced: the highest-priority
  /// healthy candidate, or [start] when there is none.
  int bestSoFar() {
    for (final c in order) {
      if (results[c] ?? false) return c;
    }
    return start;
  }

  void decide() {
    if (completer.isCompleted) return;
    // Dispatch follows priority, so nothing undispatched can outrank what is.
    for (final c in order.take(dispatched)) {
      final answer = results[c];
      if (answer == null) continue; // launch first green-tick stream immediately
      if (answer) {
        finish(c);
        return;
      }
    }
    if (dispatched == order.length) finish(start); // all failed
  }

  late final void Function() dispatchNext;

  void record(int idx, ProbeOutcome outcome) {
    // Reported before the completion guard, so a candidate that answers after
    // the check is over still explains itself rather than staying "trying"
    // on screen forever.
    onProbe?.call(idx, outcome);
    results[idx] = outcome.reached;
    // Also once decided: the replacement is for the list, not the choice.
    if (!outcome.reached && !abandoned) dispatchNext();
    decide();
  }

  dispatchNext = () {
    if (dispatched >= order.length) return;
    final idx = order[dispatched++];
    onProbe?.call(idx, ProbeOutcome.trying);
    unawaited(
      probeSource(streams[idx])
          .then((outcome) => record(idx, outcome))
          .catchError((_) => record(idx, ProbeOutcome.unhealthy)),
    );
  };

  // Armed before the probes are dispatched: a pick that has already happened
  // must win the race rather than lose it by a microtask.
  if (pick != null) {
    unawaited(
      pick.then((index) {
        if (index < 0 || index >= streams.length) return;
        finish(index);
      }),
    );
  }

  if (abandon != null) {
    unawaited(
      abandon.then((_) {
        abandoned = true;
        finish(start);
      }),
    );
  }
  deadline = Timer(budget, () => finish(bestSoFar()));

  for (var i = 0; i < limit; i++) {
    dispatchNext();
  }

  final winner = await completer.future;
  if (isCancelled?.call() ?? false) return start;
  return winner;
}

/// Whether the health probe has no way to look at this candidate, and so
/// passes it without asking: a torrent is served by the local engine once it
/// is seeded, and a bare path is a file on this device.
///
/// A pass from the probe on one of these therefore says nothing, which the
/// source list has to know before it calls one reachable.
bool isUncheckableSource(StreamResult stream) =>
    stream.url.startsWith('magnet:') ||
    stream.url.endsWith('.torrent') ||
    stream.url.startsWith('/') ||
    _servedByTorrServer(stream.url);

/// A file the app's torrent server serves from a torrent it holds - a pack
/// file the viewer picked. Its loopback address answers only while that
/// torrent is loaded, so a check says nothing about the swarm.
bool _servedByTorrServer(String url) {
  final uri = Uri.tryParse(url);
  return uri != null &&
      uri.host == '127.0.0.1' &&
      uri.path == '/stream' &&
      uri.queryParameters.containsKey('link');
}

/// The health probe for one source, outside the race: the same ranged GET and
/// HEAD, for a source opened without having been checked - picked by the
/// viewer from past the top few, or reached by failover.
Future<bool> isReachable(StreamResult stream) async =>
    (await probeSource(stream)).reached;

/// What the health probe finds out about one source, outside the race.
Future<ProbeOutcome> probeSource(StreamResult stream) async =>
    (await checkSource(stream, headAfterError: true)).outcome;

/// How long a check waits for a server's headers (spec *Error handling*:
/// "checks have the probe's 3 s timeouts").
const Duration kCheckTimeout = Duration(milliseconds: 1200);

/// A ranged GET for the first kilobyte, with the source's headers, and what it
/// answered (spec 2: "the check is the player's existing ranged GET, with the
/// source's headers, so it also yields the HTTP status").
///
/// The GET answers all the race asks in one request: whether the link
/// answers, whether its server serves byte ranges - the only way a player can
/// jump into a file over HTTP - and, from the first bytes, whether it is a
/// video at all. A HEAD proves only the first, so it is the fallback rather
/// than the lead: a server that refuses the ranged request but answers a
/// plain one still counts as reachable, with nothing said about seeking.
///
/// What recovery needs is the class (see [CheckResult]), and a dead host
/// must cost it no more than one timeout: a network error returns at once
/// with no HEAD - a refused GET means a refused HEAD - and so do the statuses
/// that settle a class. Only another 4xx, a server that may refuse ranged
/// GETs, is put to the HEAD. [headAfterError] keeps the race's HEAD after any
/// failure, which is how it finds slow hosts.
Future<CheckResult> checkSource(
  StreamResult stream, {
  bool headAfterError = false,
  Duration timeout = kCheckTimeout,
}) async {
  final watch = Stopwatch()..start();
  CheckResult done(
    CheckClass kind,
    ProbeOutcome outcome, {
    int? status,
    NetworkFault? fault,
    Duration? retryAfter,
  }) => CheckResult(
    kind: kind,
    outcome: outcome,
    status: status,
    fault: fault,
    retryAfter: retryAfter,
    elapsed: watch.elapsed,
  );

  if (isUncheckableSource(stream)) {
    return done(CheckClass.answers, ProbeOutcome.healthy);
  }
  final uri = Uri.tryParse(stream.url);
  if (uri == null || !uri.hasScheme) {
    return done(CheckClass.gone, ProbeOutcome.unhealthy);
  }
  final headers = playbackHeaders(stream);

  int? status;
  Duration? retryAfter;
  NetworkFault? fault;
  final client = http.Client();
  try {
    final request = http.Request('GET', uri);
    request.headers.addAll(headers);
    request.headers.putIfAbsent(
      'Range',
      () => 'bytes=0-${kProbeSniffBytes - 1}',
    );
    final resp = await client.send(request).timeout(timeout);
    // Nothing to range over: an empty file, which the old one-byte check
    // passed too.
    if (resp.statusCode == 416) {
      return done(CheckClass.answers, ProbeOutcome.healthy, status: 416);
    }
    if (resp.statusCode < 400) {
      final type = resp.headers['content-type'];
      // Only a page or a playlist is worth reading; a server that ignores the
      // range is sending the whole file behind these bytes.
      final head = mayBeWebPage(type)
          ? await _firstBytes(resp.stream)
                .timeout(timeout, onTimeout: () => const <int>[])
          : const <int>[];
      return done(
        CheckClass.answers,
        _outcomeOf(stream.url, uri, resp, head),
        status: resp.statusCode,
      );
    }
    status = resp.statusCode;
    retryAfter = retryAfterOf(resp.headers['retry-after'], now: clock.now());
  } catch (error) {
    fault = networkFaultOf(error);
  } finally {
    // Hangs up whatever of the body was not read.
    client.close();
  }

  final kind = status == null ? CheckClass.network : checkClassOfStatus(status);
  CheckResult refused() => done(
    kind,
    ProbeOutcome.unhealthy,
    status: status,
    fault: kind == CheckClass.network ? fault : null,
    retryAfter: kind == CheckClass.busy ? retryAfter : null,
  );
  final headDecides =
      status != null &&
      kind == CheckClass.gone &&
      !kGoneStatuses.contains(status);
  if (!headDecides && !headAfterError) return refused();

  try {
    final resp = await http.head(uri, headers: headers).timeout(timeout);
    if (resp.statusCode < 400) {
      return done(
        CheckClass.answers,
        ProbeOutcome.healthy,
        status: resp.statusCode,
      );
    }
  } catch (_) {
    // No answer to the HEAD either.
  }
  return refused();
}

/// What an answer to the ranged GET says about playing [url], which the
/// source names as [address].
ProbeOutcome _outcomeOf(
  String address,
  Uri url,
  http.BaseResponse resp,
  List<int> head,
) {
  final type = resp.headers['content-type'];
  if (isPlaylist(url, type, head)) return ProbeOutcome.healthy;
  if (isWebPage(type, head)) return ProbeOutcome.notVideo;
  // A media answer: its size is what the buffer rule sizes from.
  _rememberSize(address, resp);
  final ranged =
      resp.statusCode == 206 ||
      resp.headers.containsKey('content-range') ||
      (resp.headers['accept-ranges']?.toLowerCase().contains('bytes') ?? false);
  return ranged ? ProbeOutcome.healthy : ProbeOutcome.unseekable;
}

/// The file sizes the health probe read, by address: what the buffer rule
/// sizes from (spec 1.2), which a [ProbeOutcome] doesn't carry. The newest 64
/// are kept.
final Map<String, int> _probedSizes = <String, int>{};

/// The size the health probe read for [url], in bytes, or null when it read
/// none.
int? probedSizeOf(String url) => _probedSizes[url];

/// A media answer's file size: the total of its `Content-Range`, or the
/// `Content-Length` of a 200, which is a server ignoring the range and
/// sending the whole file.
@visibleForTesting
int? fileSizeFromHeaders(int status, Map<String, String> headers) {
  final range = headers['content-range'];
  if (range != null) {
    final total = int.tryParse(range.split('/').last.trim());
    return total != null && total > 0 ? total : null;
  }
  if (status != 200) return null;
  final length = int.tryParse(headers['content-length'] ?? '');
  return length != null && length > 0 ? length : null;
}

void _rememberSize(String url, http.BaseResponse resp) {
  final size = fileSizeFromHeaders(resp.statusCode, resp.headers);
  if (size == null) return;
  _probedSizes.remove(url);
  _probedSizes[url] = size;
  if (_probedSizes.length > 64) _probedSizes.remove(_probedSizes.keys.first);
}

/// Up to [kProbeSniffBytes] from the start of [body]. Leaving the loop early
/// cancels the subscription, so the rest is never read.
Future<List<int>> _firstBytes(Stream<List<int>> body) async {
  final bytes = <int>[];
  await for (final chunk in body) {
    final room = kProbeSniffBytes - bytes.length;
    bytes.addAll(chunk.length > room ? chunk.sublist(0, room) : chunk);
    if (bytes.length >= kProbeSniffBytes) break;
  }
  return bytes;
}
