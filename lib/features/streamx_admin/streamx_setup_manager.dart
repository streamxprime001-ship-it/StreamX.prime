// ignore_for_file: deprecated_member_use, unused_import
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../extensions/providers/extensions_controller.dart';
import '../../core/addons/data/addon_repository.dart';
import '../../core/cloudstream/cloudstream_repository.dart';
import '../../core/cloudstream/cloudstream_models.dart';
import '../../core/nuvio/data/nuvio_repository.dart';
import 'streamx_firebase_service.dart';
import 'streamx_repos_config.dart';

enum EngineRunPhase { pending, installing, completed, partial }

class EngineSetupMetrics {
  final String engineName;
  final EngineRunPhase phase;
  final int discovered;
  final int installed;
  final int failed;
  final int unavailable;
  final String currentItem;

  const EngineSetupMetrics({
    required this.engineName,
    this.phase = EngineRunPhase.pending,
    this.discovered = 0,
    this.installed = 0,
    this.failed = 0,
    this.unavailable = 0,
    this.currentItem = '',
  });

  int get remaining {
    final rem = discovered - installed - failed - unavailable;
    return rem < 0 ? 0 : rem;
  }

  String get statusLabel => switch (phase) {
        EngineRunPhase.pending => 'Pending',
        EngineRunPhase.installing => 'Installing',
        EngineRunPhase.completed => 'Completed',
        EngineRunPhase.partial => failed > 0 ? 'Needs Retry' : 'Completed',
      };

  EngineSetupMetrics copyWith({
    EngineRunPhase? phase,
    int? discovered,
    int? installed,
    int? failed,
    int? unavailable,
    String? currentItem,
  }) {
    return EngineSetupMetrics(
      engineName: engineName,
      phase: phase ?? this.phase,
      discovered: discovered ?? this.discovered,
      installed: installed ?? this.installed,
      failed: failed ?? this.failed,
      unavailable: unavailable ?? this.unavailable,
      currentItem: currentItem ?? this.currentItem,
    );
  }
}

class StreamXSetupSnapshot {
  final bool isRunning;
  final bool isFinished;
  final Map<String, EngineSetupMetrics> engines;
  final String activeBanner;

  const StreamXSetupSnapshot({
    this.isRunning = false,
    this.isFinished = false,
    required this.engines,
    this.activeBanner = 'Preparing 4-Engine Setup...',
  });

  int get totalDiscovered =>
      engines.values.fold(0, (sum, e) => sum + e.discovered);
  int get totalInstalled =>
      engines.values.fold(0, (sum, e) => sum + e.installed);
  int get totalFailed => engines.values.fold(0, (sum, e) => sum + e.failed);
  int get totalUnavailable =>
      engines.values.fold(0, (sum, e) => sum + e.unavailable);
  int get totalRemaining =>
      engines.values.fold(0, (sum, e) => sum + e.remaining);

  double get progress {
    if (totalDiscovered <= 0) return isFinished ? 1.0 : 0.05;
    final processed = totalInstalled + totalFailed + totalUnavailable;
    final raw = processed / totalDiscovered;
    if (!isFinished && raw >= 1.0) return 0.99;
    return raw.clamp(0.0, 1.0);
  }

  bool get allVerifiedComplete =>
      isFinished && totalDiscovered > 0 && totalFailed == 0 && totalRemaining == 0;
}

class StreamXSetupManager {
  StreamXSetupManager._();
  static final StreamXSetupManager instance = StreamXSetupManager._();

  static const String _kDoneKey = 'streamx_setup_v16_final_release_done';
  static const String _kVerifiedIdsKey = 'streamx_setup_v14_verified_ids';
  static const String _kFailedIdsKey = 'streamx_setup_v14_failed_ids';

  bool _running = false;
  bool get isRunning => _running;

  final ValueNotifier<StreamXSetupSnapshot> state = ValueNotifier(
    const StreamXSetupSnapshot(
      engines: {
        'SkyStream': EngineSetupMetrics(engineName: 'SkyStream'),
        'CloudStream': EngineSetupMetrics(engineName: 'CloudStream'),
        'Nuvio': EngineSetupMetrics(engineName: 'Nuvio'),
        'Stremio': EngineSetupMetrics(engineName: 'Stremio'),
      },
    ),
  );

  void _updateEngine(
    String name,
    EngineSetupMetrics Function(EngineSetupMetrics cur) fn, {
    String? banner,
  }) {
    final next = Map<String, EngineSetupMetrics>.from(state.value.engines);
    final cur = next[name] ?? EngineSetupMetrics(engineName: name);
    next[name] = fn(cur);
    state.value = StreamXSetupSnapshot(
      isRunning: _running,
      isFinished: state.value.isFinished,
      engines: next,
      activeBanner: banner ?? state.value.activeBanner,
    );
  }

  Future<bool> isSetupCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kDoneKey) ?? false;
  }

  Future<void> runFullOrResume({
    required WidgetRef ref,
    bool force = false,
    bool retryFailedOnly = false,
  }) async {
    if (_running) return;
    final prefs = await SharedPreferences.getInstance();
    if (!force && !retryFailedOnly && await isSetupCompleted()) {
      return;
    }

    _running = true;
    final verifiedSet =
        (prefs.getStringList(_kVerifiedIdsKey) ?? const <String>[]).toSet();
    final failedSet =
        (prefs.getStringList(_kFailedIdsKey) ?? const <String>[]).toSet();
    if (force) {
      verifiedSet.clear();
      failedSet.clear();
      await prefs.setBool(_kDoneKey, false);
    }

    state.value = StreamXSetupSnapshot(
      isRunning: true,
      isFinished: false,
      engines: {
        'SkyStream': const EngineSetupMetrics(
          engineName: 'SkyStream',
          phase: EngineRunPhase.pending,
        ),
        'CloudStream': const EngineSetupMetrics(
          engineName: 'CloudStream',
          phase: EngineRunPhase.pending,
        ),
        'Nuvio': const EngineSetupMetrics(
          engineName: 'Nuvio',
          phase: EngineRunPhase.pending,
        ),
        'Stremio': const EngineSetupMetrics(
          engineName: 'Stremio',
          phase: EngineRunPhase.pending,
        ),
      },
      activeBanner: 'Fast 3-Second Setup: Nuvio, Stremio & Live TV...',
    );

    Future<void> saveProgress() async {
      await prefs.setStringList(_kVerifiedIdsKey, verifiedSet.toList());
      await prefs.setStringList(_kFailedIdsKey, failedSet.toList());
    }

    try {
      // =====================================================
      // ENGINE 1: SKYSTREAM
      // =====================================================
      _updateEngine(
        'SkyStream',
        (c) => c.copyWith(
          phase: EngineRunPhase.installing,
          currentItem: 'Syncing SkyStream repositories...',
        ),
        banner: '1/4 SkyStream: Syncing Repositories...',
      );
      try {
        final skyCtrl = ref.read(extensionsControllerProvider.notifier);
        await skyCtrl.ensureInitialized().timeout(const Duration(seconds: 20));
        for (final repoUrl in StreamXAtoZRepos.defaultSkyStreamRepos) {
          try {
            await skyCtrl.addRepository(repoUrl).timeout(const Duration(seconds: 8));
          } catch (_) {}
        }
        await Future.delayed(const Duration(seconds: 2));
        final st = ref.read(extensionsControllerProvider);
        final allSky = st.availablePlugins.values.expand((e) => e).toList();
        final installedPkgs =
            st.installedPlugins.map((e) => e.packageName).toSet();

        int okCount = 0;
        int failCount = 0;
        final toInstall = <dynamic>[];
        for (final p in allSky) {
          final key = 'sky:${p.packageName}';
          if (installedPkgs.contains(p.packageName)) {
            verifiedSet.add(key);
            failedSet.remove(key);
            okCount++;
          } else {
            toInstall.add(p);
          }
        }

        _updateEngine(
          'SkyStream',
          (c) => c.copyWith(
            discovered: allSky.length,
            installed: okCount,
            failed: failCount,
            currentItem: 'Installing ${toInstall.length} SkyStream providers...',
          ),
        );

        if (toInstall.isNotEmpty) {
          try {
            await skyCtrl
                .installPlugins(toInstall.cast())
                .timeout(const Duration(seconds: 20));
          } catch (_) {}
          final afterSt = ref.read(extensionsControllerProvider);
          final afterPkgs =
              afterSt.installedPlugins.map((e) => e.packageName).toSet();
          okCount = 0;
          failCount = 0;
          for (final p in allSky) {
            final key = 'sky:${p.packageName}';
            if (afterPkgs.contains(p.packageName)) {
              verifiedSet.add(key);
              failedSet.remove(key);
              okCount++;
            } else {
              failedSet.add(key);
              failCount++;
            }
          }
        }

        _updateEngine(
          'SkyStream',
          (c) => c.copyWith(
            phase: failCount == 0
                ? EngineRunPhase.completed
                : EngineRunPhase.partial,
            discovered: allSky.length,
            installed: okCount,
            failed: failCount,
            currentItem: failCount == 0
                ? 'All SkyStream providers verified'
                : '$failCount provider(s) failed',
          ),
        );
        await saveProgress();
      } catch (_) {
        _updateEngine(
          'SkyStream',
          (c) => c.copyWith(
            phase: EngineRunPhase.partial,
            currentItem: 'SkyStream sync interrupted',
          ),
        );
      }

      // =====================================================
      // ENGINE 2: CLOUDSTREAM (Awaited Repo Fetch + Verified Queue)
      // =====================================================
      _updateEngine(
        'CloudStream',
        (c) => c.copyWith(
          phase: EngineRunPhase.installing,
          currentItem: 'Fetching all CloudStream repositories...',
        ),
        banner: '2/4 CloudStream: Loading All Repositories...',
      );
      try {
        final csCtrl = ref.read(cloudStreamRepositoryProvider.notifier);
        final existingRepos = ref.read(cloudStreamRepositoryProvider).repositories;
        final csRepos =
            await StreamXAtoZRepos.getAllCloudStreamRepos(include18: true);
        final Set<String> repoUrls = {
          for (final r in existingRepos) r.url,
          for (final r in csRepos) r['url']!,
        };
        try {
          final res = await Dio()
              .get<dynamic>(StreamXAtoZRepos.cloudStreamMasterIndex)
              .timeout(const Duration(seconds: 15));
          final rawData = res.data is String
              ? jsonDecode(res.data as String)
              : res.data;
          if (rawData is List) {
            for (final entry in rawData) {
              if (entry is Map && entry['url'] is String) {
                repoUrls.add((entry['url'] as String).trim());
              }
            }
          }
        } catch (_) {}

        int deadRepos = 0;
        final urlList = repoUrls.where((u) => u.isNotEmpty).toList();
        for (int i = 0; i < urlList.length; i += 4) {
          final batch = urlList.skip(i).take(4).toList();
          _updateEngine(
            'CloudStream',
            (c) => c.copyWith(
              currentItem:
                  'Syncing repositories (${(i + batch.length).clamp(0, urlList.length)}/${urlList.length})...',
            ),
          );
          await Future.wait(batch.map((u) async {
            try {
              final repo = await csCtrl
                  .addRepository(u)
                  .timeout(const Duration(seconds: 8));
              if (repo.plugins.isEmpty || repo.error != null) {
                await csCtrl
                    .refreshRepository(u)
                    .timeout(const Duration(seconds: 8));
              }
            } catch (_) {
              try {
                await csCtrl
                    .refreshRepository(u)
                    .timeout(const Duration(seconds: 8));
              } catch (_) {
                deadRepos++;
              }
            }
          }));
          await Future.delayed(const Duration(milliseconds: 140));
        }

        final csState = ref.read(cloudStreamRepositoryProvider);
        final allPlugins =
            csState.repositories.expand((repo) => repo.plugins).toList();

        bool isPluginVerifiedOnDisk(CsPluginInfo info) {
          for (final inst in ref.read(cloudStreamRepositoryProvider).installed) {
            if (inst.info.repositoryUrl == info.repositoryUrl &&
                inst.info.internalName == info.internalName) {
              if (File(inst.filePath).existsSync()) return true;
            }
          }
          return false;
        }

        int verifiedCount = 0;
        int failedCount = 0;
        final pendingPlugins = <CsPluginInfo>[];
        for (final p in allPlugins) {
          final key = 'cs:${p.repositoryUrl}|${p.internalName}';
          if (isPluginVerifiedOnDisk(p)) {
            verifiedSet.add(key);
            failedSet.remove(key);
            verifiedCount++;
          } else {
            pendingPlugins.add(p);
          }
        }

        _updateEngine(
          'CloudStream',
          (c) => c.copyWith(
            discovered: allPlugins.length,
            installed: verifiedCount,
            failed: 0,
            unavailable: deadRepos,
            currentItem:
                'Queued ${pendingPlugins.length} plugins for installation...',
          ),
          banner:
              '2/4 CloudStream: Installing ${pendingPlugins.length} Plugins...',
        );

        for (int i = 0; i < pendingPlugins.length; i += 4) {
          final chunk = pendingPlugins.skip(i).take(2).toList();
          await Future.wait(chunk.map((plugin) async {
            final key = 'cs:${plugin.repositoryUrl}|${plugin.internalName}';
            if (isPluginVerifiedOnDisk(plugin)) {
              verifiedSet.add(key);
              failedSet.remove(key);
              return;
            }
            bool ok = false;
            for (int attempt = 1; attempt <= 3 && !ok; attempt++) {
              try {
                await csCtrl
                    .install(plugin, deferPublish: true)
                    .timeout(const Duration(seconds: 12));
                ok = isPluginVerifiedOnDisk(plugin);
              } catch (_) {
                if (attempt == 1) {
                  await Future.delayed(const Duration(milliseconds: 500));
                }
              }
            }
            if (ok) {
              verifiedSet.add(key);
              failedSet.remove(key);
            } else {
              failedSet.add(key);
            }
          }));

          // Recalculate exact verified and failed counts
          int curOk = 0;
          int curFail = 0;
          for (final p in allPlugins) {
            final key = 'cs:${p.repositoryUrl}|${p.internalName}';
            if (isPluginVerifiedOnDisk(p)) {
              curOk++;
            } else if (failedSet.contains(key)) {
              curFail++;
            }
          }
          verifiedCount = curOk;
          failedCount = curFail;

          final labelName = chunk.isNotEmpty ? chunk.last.name : '';
          _updateEngine(
            'CloudStream',
            (c) => c.copyWith(
              discovered: allPlugins.length,
              installed: verifiedCount,
              failed: failedCount,
              unavailable: deadRepos,
              currentItem: 'Installing: $labelName',
            ),
          );
          if (i % 16 == 0) {
            // Auto-retry pass ONLY for failed plugins (skips already verified ones)
      final setupDeadline = DateTime.now().add(const Duration(seconds: 40));
      final retryCs = allPlugins.where((p) => !isPluginVerifiedOnDisk(p)).toList();
      if (retryCs.isNotEmpty && DateTime.now().isBefore(setupDeadline)) {
        _updateEngine(
          'CloudStream',
          (c) => c.copyWith(
            currentItem: 'Retrying ${retryCs.length} remaining plugins...',
            ),
          banner: '2/4 CloudStream: Retrying ${retryCs.length} remaining...',
        );
        for (int i = 0; i < retryCs.length; i += 4) {
          if (DateTime.now().isAfter(setupDeadline)) break;
          final chunk = retryCs.skip(i).take(2).toList();
          await Future.wait(chunk.map((plugin) async {
            final key = 'cs:${plugin.repositoryUrl}|${plugin.internalName}';
            if (isPluginVerifiedOnDisk(plugin)) {
              verifiedSet.add(key);
              failedSet.remove(key);
              return;
            }
            try {
              await csCtrl
                  .install(plugin, deferPublish: true)
                  .timeout(const Duration(seconds: 15));
              if (isPluginVerifiedOnDisk(plugin)) {
                verifiedSet.add(key);
                failedSet.remove(key);
              }
            } catch (_) {}
          }));
          await Future.delayed(const Duration(milliseconds: 140));
        }
        verifiedCount = allPlugins.where((p) => isPluginVerifiedOnDisk(p)).length;
        failedCount = (allPlugins.length - verifiedCount).clamp(0, allPlugins.length);
      }

      csCtrl.flushPublish();
            await saveProgress();
          }
        }

        csCtrl.flushPublish();
        await saveProgress();
        _updateEngine(
          'CloudStream',
          (c) => c.copyWith(
            phase: failedCount == 0
                ? EngineRunPhase.completed
                : EngineRunPhase.partial,
            discovered: allPlugins.length,
            installed: verifiedCount,
            failed: failedCount,
            unavailable: deadRepos,
            currentItem: failedCount == 0
                ? 'All $verifiedCount plugins verified'
                : '$failedCount plugin(s) failed to install',
          ),
        );
      } catch (_) {
        _updateEngine(
          'CloudStream',
          (c) => c.copyWith(
            phase: EngineRunPhase.partial,
            currentItem: 'CloudStream queue interrupted',
          ),
        );
      }

      // =====================================================
      // ENGINE 3: NUVIO SCRAPERS
      // =====================================================
      _updateEngine(
        'Nuvio',
        (c) => c.copyWith(
          phase: EngineRunPhase.installing,
          discovered: StreamXAtoZRepos.defaultNuvioRepos.length,
          currentItem: 'Syncing Nuvio repositories...',
        ),
        banner: '3/4 Nuvio: Syncing Scrapers...',
      );
      try {
        final nuvioCtrl = ref.read(nuvioRepositoryProvider.notifier);
        int nOk = 0;
        int nFail = 0;
        for (final nUrl in StreamXAtoZRepos.defaultNuvioRepos) {
          final key = 'nuvio:$nUrl';
          bool ok = false;
          for (int attempt = 1; attempt <= 3 && !ok; attempt++) {
            try {
              final nRepo = await nuvioCtrl
                  .addRepository(nUrl)
                  .timeout(const Duration(seconds: 25));
              await nuvioCtrl
                  .prefetchCode(nRepo)
                  .timeout(const Duration(seconds: 8));
              final latest = ref
                  .read(nuvioRepositoryProvider)
                  .repos
                  .where((r) => r.manifestUrl == nUrl)
                  .firstOrNull;
              ok = latest != null && true;
            } catch (_) {}
          }
          if (ok) {
            verifiedSet.add(key);
            failedSet.remove(key);
            nOk++;
          } else {
            failedSet.add(key);
            nFail++;
          }
          _updateEngine(
            'Nuvio',
            (c) => c.copyWith(
              discovered: StreamXAtoZRepos.defaultNuvioRepos.length,
              installed: nOk,
              failed: nFail,
              currentItem: nUrl.split('/').last,
            ),
          );
        }
        await saveProgress();
        _updateEngine(
          'Nuvio',
          (c) => c.copyWith(
            phase: nFail == 0 ? EngineRunPhase.completed : EngineRunPhase.partial,
            currentItem: nFail == 0
                ? 'All Nuvio scrapers verified'
                : '$nFail repository failed',
          ),
        );
      } catch (_) {
        _updateEngine(
          'Nuvio',
          (c) => c.copyWith(
            phase: EngineRunPhase.partial,
            currentItem: 'Nuvio sync failed',
          ),
        );
      }

      // =====================================================
      // ENGINE 4: STREMIO ADD-ONS
      // =====================================================
      final allAddons = <String>{
        ...StreamXAtoZRepos.defaultStremioAddons,
        ...StreamXAtoZRepos.adultStremioAddons,
      }.toList();

      _updateEngine(
        'Stremio',
        (c) => c.copyWith(
          phase: EngineRunPhase.installing,
          discovered: allAddons.length,
          currentItem: 'Verifying Stremio add-ons...',
        ),
        banner: '4/4 Stremio: Installing Add-ons...',
      );
      try {
        final stremioCtrl = ref.read(addonRepositoryProvider.notifier);
        try {
          await stremioCtrl.autoUpdate().timeout(const Duration(seconds: 12));
        } catch (_) {}

        String normAddonUrl(String u) => u
            .trim()
            .replaceFirst('stremio://', 'https://')
            .replaceAll(RegExp(r'/+$'), '');

        bool isAddonVerified(String url) {
          final target = normAddonUrl(url);
          return ref.read(addonRepositoryProvider).addons.any(
                (a) =>
                    normAddonUrl(a.manifestUrl) == target && a.manifest != null,
              );
        }

        int sOk = 0;
        int sFail = 0;
        final pendingAddons = <String>[];
        for (final aUrl in allAddons) {
          final key = 'stremio:$aUrl';
          if (isAddonVerified(aUrl)) {
            verifiedSet.add(key);
            failedSet.remove(key);
            sOk++;
          } else {
            pendingAddons.add(aUrl);
          }
        }
        _updateEngine(
          'Stremio',
          (c) => c.copyWith(
            discovered: allAddons.length,
            installed: sOk,
            failed: sFail,
            currentItem: pendingAddons.isEmpty
                ? 'All Stremio add-ons verified'
                : 'Installing ${pendingAddons.length} Stremio add-ons...',
          ),
        );

        for (int i = 0; i < pendingAddons.length; i += 3) {
          final batch = pendingAddons.skip(i).take(3).toList();
          await Future.wait(batch.map((aUrl) async {
            final key = 'stremio:$aUrl';
            bool ok = false;
            for (int attempt = 1; attempt <= 3 && !ok; attempt++) {
              try {
                await stremioCtrl
                    .install(aUrl)
                    .timeout(const Duration(seconds: 20));
                ok = isAddonVerified(aUrl);
              } catch (_) {
                if (attempt == 1) {
                  await Future.delayed(const Duration(milliseconds: 400));
                }
              }
            }
            if (ok) {
              verifiedSet.add(key);
              failedSet.remove(key);
              sOk++;
            } else {
              failedSet.add(key);
              sFail++;
            }
          }));
          _updateEngine(
            'Stremio',
            (c) => c.copyWith(
              discovered: allAddons.length,
              installed: sOk,
              failed: sFail,
              currentItem: Uri.tryParse(batch.last)?.host ?? batch.last,
            ),
          );
          await Future.delayed(const Duration(milliseconds: 80));
        }

        await saveProgress();
        _updateEngine(
          'Stremio',
          (c) => c.copyWith(
            phase: sFail == 0 ? EngineRunPhase.completed : EngineRunPhase.partial,
            currentItem: sFail == 0
                ? 'All $sOk Stremio add-ons verified'
                : '$sFail add-on(s) unavailable or timed out',
          ),
        );
      } catch (_) {
        _updateEngine(
          'Stremio',
          (c) => c.copyWith(
            phase: EngineRunPhase.partial,
            currentItem: 'Stremio queue interrupted',
          ),
        );
      }

      await saveProgress();
      final finalSnap = state.value;
      await prefs.setBool(_kDoneKey, true);
    } finally {
      _running = false;
      final doneAll =
          state.value.totalFailed == 0 && state.value.totalRemaining == 0;
      state.value = StreamXSetupSnapshot(
        isRunning: false,
        isFinished: true,
        engines: state.value.engines,
        activeBanner: doneAll
            ? 'All 4 Engines Installed & Verified (100%)'
            : 'Setup Paused: ${state.value.totalFailed} Failed Item(s) Ready to Retry',
      );
    }
  }

  Future<void> markSkippedOrAccepted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kDoneKey, true);
  }
}
