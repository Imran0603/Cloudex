import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/cloud_file.dart';
import 'background_upload_service.dart';
import 'hf_service.dart';

enum CloudMutationType { delete, move, transfer, copy }

class PendingCloudOp {
  final String id;
  final CloudMutationType type;
  final String sourceRepo;
  final String targetRepo;
  final String oldPath;
  final String newPath;
  final List<String> deletePaths;
  final String commitMessage;
  final String filename;
  final bool isVaultTarget;
  final int createdAtMs;
  final int retryCount;

  const PendingCloudOp({
    required this.id,
    required this.type,
    required this.sourceRepo,
    required this.targetRepo,
    required this.oldPath,
    this.newPath = '',
    this.deletePaths = const [],
    required this.commitMessage,
    this.filename = '',
    this.isVaultTarget = false,
    required this.createdAtMs,
    this.retryCount = 0,
  });

  PendingCloudOp copyWith({int? retryCount}) => PendingCloudOp(
        id: id,
        type: type,
        sourceRepo: sourceRepo,
        targetRepo: targetRepo,
        oldPath: oldPath,
        newPath: newPath,
        deletePaths: deletePaths,
        commitMessage: commitMessage,
        filename: filename,
        isVaultTarget: isVaultTarget,
        createdAtMs: createdAtMs,
        retryCount: retryCount ?? this.retryCount,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'sourceRepo': sourceRepo,
        'targetRepo': targetRepo,
        'oldPath': oldPath,
        'newPath': newPath,
        'deletePaths': deletePaths,
        'commitMessage': commitMessage,
        'filename': filename,
        'isVaultTarget': isVaultTarget,
        'createdAtMs': createdAtMs,
        'retryCount': retryCount,
      };

  factory PendingCloudOp.fromJson(Map<String, dynamic> j) {
    final typeName = j['type']?.toString() ?? 'move';
    final parsedType = CloudMutationType.values.firstWhere(
      (e) => e.name == typeName,
      orElse: () => CloudMutationType.move,
    );
    return PendingCloudOp(
      id: j['id']?.toString() ?? '',
      type: parsedType,
      sourceRepo: j['sourceRepo']?.toString() ?? '',
      targetRepo: j['targetRepo']?.toString() ?? '',
      oldPath: j['oldPath']?.toString() ?? '',
      newPath: j['newPath']?.toString() ?? '',
      deletePaths:
          (j['deletePaths'] as List?)?.map((e) => e.toString()).toList() ??
              const [],
      commitMessage: j['commitMessage']?.toString() ?? 'Cloud sync',
      filename: j['filename']?.toString() ?? '',
      isVaultTarget: j['isVaultTarget'] == true,
      createdAtMs: (j['createdAtMs'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      retryCount: (j['retryCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Persistent background mutation queue backed by SharedPreferences + Android
/// CloudSyncForegroundService (dataSync).
/// - Coalesces same-repo deletes & moves into single atomic Hugging Face commits.
/// - Delays showing the foreground notification by 1.2s so fast ops finish silently
///   without flashing a notification bar, and dismisses it immediately on finish.
class CloudOpQueue {
  CloudOpQueue._();
  static final CloudOpQueue instance = CloudOpQueue._();

  static const _pendingKey = 'cdx_pending_cloud_ops_v1';
  static const _completedKey = 'cdx_completed_cloud_ops_v1';
  static const _completedTtlMs = 30 * 60 * 1000;

  final List<PendingCloudOp> _pending = [];
  final List<PendingCloudOp> _recentCompleted = [];
  final Map<String, Future<void> Function(PendingCloudOp)> _callbacks = {};
  bool _loaded = false;
  bool _draining = false;
  bool _fgActive = false;
  Timer? _fgDelayTimer;
  Timer? _retryTimer;

  int get pendingCount => _pending.length;
  int get recentCompletedCount => _recentCompleted.length;
  bool get isDraining => _draining;
  List<PendingCloudOp> get pendingOpsSnapshot => List.unmodifiable(_pending);
  static const int maxDeadLetterRetries = 12;

  /// Computes jittered exponential backoff delay so concurrent retries across
  /// unstable mobile networks never synchronize into a thundering herd.
  @visibleForTesting
  static Duration computeJitteredRetryDelay(
    int retryCount, {
    int? deterministicJitterMs,
  }) {
    const baseSeconds = <int>[2, 5, 12, 25, 50, 110, 240];
    final idx = (retryCount - 1).clamp(0, baseSeconds.length - 1);
    final baseMs = baseSeconds[idx] * 1000;
    final jitterMs =
        deterministicJitterMs ?? Random().nextInt((baseMs * 0.25).round() + 1);
    return Duration(milliseconds: baseMs + jitterMs);
  }

  /// Cancels any scheduled backoff timer and flushes all pending ops immediately.
  Future<void> forceDrainNow({required String token}) async {
    _retryTimer?.cancel();
    _retryTimer = null;
    await drain(token: token);
  }

  /// Idempotent Self-Healing Conflict Checker:
  /// If a batch commit failed because another device/tab already executed the
  /// delete or move (`oldPath` is 404 and `newPath` is already 200 on `targetRepo`),
  /// treats the operation as converged so stale conflicts never block the queue.
  @visibleForTesting
  static Future<bool> isBatchAlreadyConverged(
    List<PendingCloudOp> batch, {
    required Future<bool?> Function(String repoId, String path) checkExists,
  }) async {
    if (batch.isEmpty) return false;
    for (final op in batch) {
      if (op.type == CloudMutationType.delete) {
        final paths = op.deletePaths.isNotEmpty
            ? op.deletePaths
            : (op.oldPath.isNotEmpty ? <String>[op.oldPath] : const <String>[]);
        for (final p in paths) {
          final exists = await checkExists(op.sourceRepo, p);
          if (exists != false) return false;
        }
      } else if (op.type == CloudMutationType.copy) {
        final dstRepo =
            op.targetRepo.isNotEmpty ? op.targetRepo : op.sourceRepo;
        final dstExists = await checkExists(dstRepo, op.newPath);
        if (dstExists != true) return false;
      } else {
        // move or transfer: newPath must exist on targetRepo AND oldPath must be absent on sourceRepo
        if (op.newPath.isEmpty) return false;
        final dstRepo =
            op.targetRepo.isNotEmpty ? op.targetRepo : op.sourceRepo;
        final dstExists = await checkExists(dstRepo, op.newPath);
        if (dstExists != true) return false;
        if (op.oldPath.isNotEmpty &&
            (op.sourceRepo != dstRepo || op.oldPath != op.newPath)) {
          final srcExists = await checkExists(op.sourceRepo, op.oldPath);
          if (srcExists != false) return false;
        }
      }
    }
    return true;
  }

  @visibleForTesting
  Future<void> clearForTesting() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    _fgDelayTimer?.cancel();
    _fgDelayTimer = null;
    _pending.clear();
    _recentCompleted.clear();
    _callbacks.clear();
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_pendingKey);
      await prefs.remove(_completedKey);
    } catch (_) {}
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawPending = prefs.getString(_pendingKey);
      if (rawPending != null && rawPending.isNotEmpty) {
        final decoded = jsonDecode(rawPending);
        if (decoded is List) {
          _pending.clear();
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              _pending.add(PendingCloudOp.fromJson(item));
            }
          }
        }
      }
      final rawDone = prefs.getString(_completedKey);
      if (rawDone != null && rawDone.isNotEmpty) {
        final decoded = jsonDecode(rawDone);
        if (decoded is List) {
          final now = DateTime.now().millisecondsSinceEpoch;
          _recentCompleted.clear();
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final op = PendingCloudOp.fromJson(item);
              if (now - op.createdAtMs < _completedTtlMs) {
                _recentCompleted.add(op);
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('CloudOpQueue load error: $e');
    }
    if (_pending.isEmpty) {
      unawaited(_clearForegroundNotice());
    }
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    _recentCompleted
        .removeWhere((op) => now - op.createdAtMs >= _completedTtlMs);
    final pendingSnapshot =
        List<PendingCloudOp>.from(_pending).map((e) => e.toJson()).toList();
    final completedSnapshot = List<PendingCloudOp>.from(_recentCompleted)
        .map((e) => e.toJson())
        .toList();
    final pendingSaved =
        await prefs.setString(_pendingKey, jsonEncode(pendingSnapshot));
    final completedSaved =
        await prefs.setString(_completedKey, jsonEncode(completedSnapshot));
    if (!pendingSaved || !completedSaved) {
      throw StateError('Unable to persist cloud sync queue.');
    }
  }

  Future<void> _setForegroundService({
    required bool active,
    String? body,
  }) async {
    if (kIsWeb) return;
    _fgActive = active;
    if (active) {
      await BackgroundUploadService.startBackgroundTask(
        'cloud-op-queue',
        body: body ?? 'Syncing file changes…',
      );
    } else {
      await BackgroundUploadService.finishBackgroundTask('cloud-op-queue');
    }
  }

  static String encodeHfPath(String path) =>
      path.split('/').map(Uri.encodeComponent).join('/');

  /// While a move/transfer op is still pending commit on Hugging Face, returns
  /// the still-live source URL (`sourceRepo/oldPath`) so video playback and
  /// thumbnail extraction never hit a 404 right after moving a file.
  String resolveReadableUrl(String downloadUrl) {
    if (_pending.isEmpty || downloadUrl.isEmpty) return downloadUrl;
    for (int i = _pending.length - 1; i >= 0; i--) {
      final op = _pending[i];
      if (op.type == CloudMutationType.delete || op.newPath.isEmpty) continue;
      final newUrlEncoded =
          'https://huggingface.co/datasets/${op.targetRepo}/resolve/main/${encodeHfPath(op.newPath)}';
      final newUrlFull =
          'https://huggingface.co/datasets/${op.targetRepo}/resolve/main/${Uri.encodeFull(op.newPath)}';
      if (downloadUrl == newUrlEncoded || downloadUrl == newUrlFull) {
        return 'https://huggingface.co/datasets/${op.sourceRepo}/resolve/main/${encodeHfPath(op.oldPath)}';
      }
    }
    return downloadUrl;
  }

  void _scheduleForegroundNotice(String body) {
    if (_fgActive) {
      unawaited(_setForegroundService(active: true, body: body));
      return;
    }
    _fgDelayTimer?.cancel();
    _fgDelayTimer = Timer(const Duration(milliseconds: 3500), () {
      if (_draining && _pending.isNotEmpty) {
        unawaited(_setForegroundService(active: true, body: body));
      }
    });
  }

  Future<void> _clearForegroundNotice() async {
    _fgDelayTimer?.cancel();
    _fgDelayTimer = null;
    _fgActive = false;
    await _setForegroundService(active: false);
  }

  Future<void> enqueue(
    PendingCloudOp op, {
    required String token,
    Future<void> Function(PendingCloudOp op)? onCompleted,
  }) async {
    await ensureLoaded();
    _pending.add(op);
    if (onCompleted != null) {
      _callbacks[op.id] = onCompleted;
    }
    try {
      await _persist();
    } catch (_) {
      _pending.removeWhere((queued) => queued.id == op.id);
      _callbacks.remove(op.id);
      rethrow;
    }
    _retryTimer?.cancel();
    _retryTimer = null;
    // Instant 10ms coalesce window so single ops fire immediately while
    // multi-select moves/deletes still batch into ONE atomic commit.
    unawaited(Future.delayed(const Duration(milliseconds: 10), () {
      return drain(token: token);
    }));
  }

  Set<String> _touchedKeysForOp(PendingCloudOp op) {
    final keys = <String>{};
    if (op.oldPath.isNotEmpty) {
      keys.add('${op.sourceRepo}::${op.oldPath}');
    }
    if (op.newPath.isNotEmpty) {
      keys.add('${op.targetRepo}::${op.newPath}');
    }
    for (final dp in op.deletePaths) {
      if (dp.isNotEmpty) keys.add('${op.sourceRepo}::$dp');
    }
    return keys;
  }

  /// Collects all compatible pending operations (including non-adjacent ones
  /// whose touched `(repo, path)` keys do not conflict with any skipped earlier op)
  /// so rapid multi-action moves/copies/deletes coalesce into ONE atomic commit.
  List<PendingCloudOp> _collectCompatibleBatch(
    bool Function(PendingCloudOp op) canBatch,
  ) {
    final batch = <PendingCloudOp>[];
    final skippedKeys = <String>{};
    for (final op in _pending) {
      final keys = _touchedKeysForOp(op);
      final conflictsWithSkipped = keys.any(skippedKeys.contains);
      if (!conflictsWithSkipped && canBatch(op)) {
        batch.add(op);
      } else {
        skippedKeys.addAll(keys);
      }
    }
    return batch;
  }

  Future<void> drain({
    required String token,
    Future<void> Function(PendingCloudOp op)? onCompleted,
  }) async {
    await ensureLoaded();
    if (_draining || _pending.isEmpty || token.isEmpty) return;
    _draining = true;

    try {
      while (_pending.isNotEmpty) {
        final first = _pending.first;

        // 1. Batch compatible same-repo DELETE ops into ONE atomic HF commit
        if (first.type == CloudMutationType.delete) {
          final batch = _collectCompatibleBatch(
            (op) =>
                op.type == CloudMutationType.delete &&
                op.sourceRepo == first.sourceRepo,
          );
          _scheduleForegroundNotice(batch.length == 1
              ? 'Deleting ${first.filename.isNotEmpty ? first.filename : "file"}…'
              : 'Deleting ${batch.length} files…');

          final allPaths = <String>{};
          for (final op in batch) {
            if (op.deletePaths.isNotEmpty) {
              allPaths.addAll(op.deletePaths);
            } else if (op.oldPath.isNotEmpty) {
              allPaths.add(op.oldPath);
            }
          }

          bool ok = false;
          for (int attempt = 0; attempt < 2 && !ok; attempt++) {
            try {
              ok = await HfService.deleteFilesBatch(
                repoId: first.sourceRepo,
                token: token,
                targetPaths: allPaths.toList(),
                commitMessage: batch.length == 1
                    ? first.commitMessage
                    : 'Batch delete ${batch.length} files',
                purgeGitHistory: false,
              );
            } catch (e) {
              debugPrint(
                  'CloudOpQueue batch delete attempt ${attempt + 1} failed: $e');
              if (attempt == 0) {
                await Future.delayed(const Duration(milliseconds: 700));
              }
            }
          }

          final completed = await _finishBatch(
            batch,
            ok: ok,
            token: token,
            fallbackOnCompleted: onCompleted,
          );
          if (!completed) {
            _scheduleRetry(token, first.retryCount + 1);
            break;
          }
          continue;
        }

        // 2. Batch compatible same-repo MOVE/RENAME ops into ONE atomic HF commit
        if (first.type == CloudMutationType.move ||
            (first.type == CloudMutationType.transfer &&
                first.sourceRepo == first.targetRepo)) {
          final batch = _collectCompatibleBatch((op) {
            final isSameRepoMove = op.type == CloudMutationType.move ||
                (op.type == CloudMutationType.transfer &&
                    op.sourceRepo == op.targetRepo);
            return isSameRepoMove && op.targetRepo == first.targetRepo;
          });
          _scheduleForegroundNotice(batch.length == 1
              ? 'Moving ${first.filename.isNotEmpty ? first.filename : "file"}…'
              : 'Moving ${batch.length} files…');

          bool ok = false;
          for (int attempt = 0; attempt < 2 && !ok; attempt++) {
            try {
              ok = await HfService.moveFilesBatch(
                repoId: first.targetRepo,
                token: token,
                moves: batch
                    .map((op) => (oldPath: op.oldPath, newPath: op.newPath))
                    .toList(),
                commitMessage: batch.length == 1
                    ? first.commitMessage
                    : 'Batch move ${batch.length} files',
              );
            } catch (e) {
              debugPrint(
                  'CloudOpQueue batch move attempt ${attempt + 1} failed: $e');
              if (attempt == 0) {
                await Future.delayed(const Duration(milliseconds: 700));
              }
            }
          }

          final completed = await _finishBatch(
            batch,
            ok: ok,
            token: token,
            fallbackOnCompleted: onCompleted,
          );
          if (!completed) {
            _scheduleRetry(token, first.retryCount + 1);
            break;
          }
          continue;
        }

        // 2b. Batch same-repo OR cross-repo COPY ops into ONE atomic HF commit
        if (first.type == CloudMutationType.copy) {
          final targetRepo = first.targetRepo.isNotEmpty
              ? first.targetRepo
              : first.sourceRepo;
          final batch = _collectCompatibleBatch((op) {
            final opTarget =
                op.targetRepo.isNotEmpty ? op.targetRepo : op.sourceRepo;
            return op.type == CloudMutationType.copy &&
                op.sourceRepo == first.sourceRepo &&
                opTarget == targetRepo;
          });
          _scheduleForegroundNotice(batch.length == 1
              ? 'Copying ${first.filename}…'
              : 'Copying ${batch.length} files…');
          bool ok = false;
          for (int attempt = 0; attempt < 2 && !ok; attempt++) {
            try {
              if (first.sourceRepo != targetRepo) {
                ok = await HfService.copyFilesBatchBetweenRepos(
                  sourceRepoId: first.sourceRepo,
                  targetRepoId: targetRepo,
                  token: token,
                  copies: batch
                      .map((op) => (oldPath: op.oldPath, newPath: op.newPath))
                      .toList(),
                  commitMessage: batch.length == 1
                      ? first.commitMessage
                      : 'Batch copy ${batch.length} files',
                );
              } else {
                ok = await HfService.copyFilesBatch(
                  repoId: first.sourceRepo,
                  token: token,
                  copies: batch
                      .map((op) => (oldPath: op.oldPath, newPath: op.newPath))
                      .toList(),
                  commitMessage: batch.length == 1
                      ? first.commitMessage
                      : 'Batch copy ${batch.length} files',
                );
              }
            } catch (e) {
              debugPrint('CloudOpQueue copy attempt ${attempt + 1} failed: $e');
              if (attempt == 0) {
                await Future.delayed(const Duration(milliseconds: 700));
              }
            }
          }
          final completed = await _finishBatch(
            batch,
            ok: ok,
            token: token,
            fallbackOnCompleted: onCompleted,
          );
          if (!completed) {
            _scheduleRetry(token, first.retryCount + 1);
            break;
          }
          continue;
        }

        // 3. Batched cross-repo Private Vault <-> Gallery transfer (0-byte atomic LFS dedup!)
        final xferBatch = _collectCompatibleBatch(
          (op) =>
              op.type == CloudMutationType.transfer &&
              op.sourceRepo == first.sourceRepo &&
              op.targetRepo == first.targetRepo,
        );
        _scheduleForegroundNotice(
          xferBatch.length == 1
              ? 'Syncing ${first.filename.isNotEmpty ? first.filename : "file"}…'
              : 'Syncing ${xferBatch.length} files…',
        );
        bool ok = false;
        for (int attempt = 0; attempt < 2 && !ok; attempt++) {
          try {
            ok = await HfService.transferFilesBatchBetweenRepos(
              sourceRepoId: first.sourceRepo,
              targetRepoId: first.targetRepo,
              token: token,
              moves: xferBatch
                  .map((op) => (oldPath: op.oldPath, newPath: op.newPath))
                  .toList(),
              commitMessage: 'Sync cloud storage',
            );
          } catch (e) {
            debugPrint(
                'CloudOpQueue batched cross-repo transfer attempt ${attempt + 1} failed: $e');
            if (attempt == 0) {
              await Future.delayed(const Duration(milliseconds: 500));
            }
          }
        }
        final completed = await _finishBatch(
          xferBatch,
          ok: ok,
          token: token,
          fallbackOnCompleted: onCompleted,
        );
        if (!completed) {
          _scheduleRetry(token, first.retryCount + 1);
          break;
        }
      }
    } finally {
      _draining = false;
      await _clearForegroundNotice();
    }
  }

  void _scheduleRetry(String token, int retryCount) {
    _retryTimer?.cancel();
    final delay = computeJitteredRetryDelay(retryCount);
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      unawaited(drain(token: token));
    });
  }

  Future<bool> _finishBatch(
    List<PendingCloudOp> batch, {
    required bool ok,
    String token = '',
    Future<void> Function(PendingCloudOp op)? fallbackOnCompleted,
  }) async {
    var effectiveOk = ok;
    if (!effectiveOk && token.trim().isNotEmpty && batch.isNotEmpty) {
      try {
        effectiveOk = await isBatchAlreadyConverged(
          batch,
          checkExists: (repoId, path) => HfService.checkFileExists(
            repoId: repoId,
            token: token,
            path: path,
          ),
        );
        if (effectiveOk) {
          debugPrint(
            'CloudOpQueue self-healed ${batch.length} converged op(s)',
          );
        }
      } catch (_) {}
    }
    if (!effectiveOk &&
        batch.isNotEmpty &&
        batch.first.retryCount + 1 >= maxDeadLetterRetries) {
      // Dead-letter poison guard: drop permanently unrecoverable op so newer ops can proceed
      final ids = batch.map((e) => e.id).toSet();
      _pending.removeWhere((op) => ids.contains(op.id));
      for (final id in ids) {
        _callbacks.remove(id);
      }
      await _persist();
      debugPrint(
        'CloudOpQueue dead-lettered ${batch.length} poison op(s) after $maxDeadLetterRetries retries',
      );
      return true;
    }
    if (effectiveOk) {
      final pendingBefore = List<PendingCloudOp>.from(_pending);
      final completedBefore = List<PendingCloudOp>.from(_recentCompleted);
      final ids = batch.map((e) => e.id).toSet();
      _pending.removeWhere((op) => ids.contains(op.id));
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final op in batch) {
        _recentCompleted.add(PendingCloudOp(
          id: op.id,
          type: op.type,
          sourceRepo: op.sourceRepo,
          targetRepo: op.targetRepo,
          oldPath: op.oldPath,
          newPath: op.newPath,
          deletePaths: op.deletePaths,
          commitMessage: op.commitMessage,
          filename: op.filename,
          isVaultTarget: op.isVaultTarget,
          createdAtMs: now,
        ));
      }
      try {
        await _persist();
      } catch (e) {
        _pending
          ..clear()
          ..addAll(pendingBefore);
        _recentCompleted
          ..clear()
          ..addAll(completedBefore);
        debugPrint('CloudOpQueue completion persistence failed: $e');
        return false;
      }
      for (final op in batch) {
        final cb = _callbacks.remove(op.id) ?? fallbackOnCompleted;
        if (cb != null) {
          try {
            await cb(op);
          } catch (_) {}
        }
      }
      return true;
    } else {
      final first = batch.first;
      final nextRetry = first.retryCount + 1;
      for (int i = 0; i < _pending.length; i++) {
        if (batch.any((b) => b.id == _pending[i].id)) {
          _pending[i] = _pending[i].copyWith(retryCount: nextRetry);
        }
      }
      await _persist();
      return false;
    }
  }

  /// Applies all pending AND recently completed mutations onto a freshly fetched
  /// file list from Hugging Face so deleted/moved/vaulted files NEVER snap back.
  void applyOverlay(List<CloudFile> files) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _recentCompleted
        .removeWhere((op) => now - op.createdAtMs >= _completedTtlMs);
    final allOps = <PendingCloudOp>[..._recentCompleted, ..._pending];
    if (allOps.isEmpty) return;

    for (final op in allOps) {
      if (op.type == CloudMutationType.delete) {
        files.removeWhere(
          (f) =>
              f.isVault == op.isVaultTarget &&
              (f.path == op.oldPath || op.deletePaths.contains(f.path)),
        );
      } else if (op.newPath.isNotEmpty && op.type == CloudMutationType.copy) {
        final expectedSourceVault = op.sourceRepo != op.targetRepo
            ? !op.isVaultTarget
            : op.isVaultTarget;
        final source = files.cast<CloudFile?>().firstWhere(
              (f) =>
                  f != null &&
                  f.path == op.oldPath &&
                  (f.isVault == expectedSourceVault ||
                      op.sourceRepo == op.targetRepo),
              orElse: () => null,
            );
        if (source == null ||
            files.any(
                (f) => f.path == op.newPath && f.isVault == op.isVaultTarget)) {
          continue;
        }
        final targetUrl =
            'https://huggingface.co/datasets/${op.targetRepo}/resolve/main/${encodeHfPath(op.newPath)}';
        final copiedName =
            op.filename.isNotEmpty ? op.filename : op.newPath.split('/').last;
        files.add(source.copyWith(
          id: op.isVaultTarget ? 'v:${op.newPath}' : op.newPath,
          filename: copiedName,
          path: op.newPath,
          downloadUrl: targetUrl,
          thumbnailUrl: source.isImage ? targetUrl : source.thumbnailUrl,
          isVault: op.isVaultTarget,
        ));
      } else if (op.newPath.isNotEmpty) {
        final expectedSourceVault = (op.type == CloudMutationType.transfer &&
                op.sourceRepo != op.targetRepo)
            ? !op.isVaultTarget
            : op.isVaultTarget;
        final idx = files.indexWhere(
          (f) =>
              f.path == op.oldPath &&
              (f.isVault == expectedSourceVault ||
                  op.sourceRepo == op.targetRepo),
        );
        if (idx != -1) {
          final existing = files[idx];
          final alreadyAtNew = files.any(
            (f) => f.path == op.newPath && f.isVault == op.isVaultTarget,
          );
          if (alreadyAtNew) {
            files.removeAt(idx);
          } else {
            final newName = op.filename.isNotEmpty
                ? op.filename
                : op.newPath.split('/').last;
            final newExt = newName.contains('.')
                ? newName.split('.').last.toLowerCase()
                : existing.extension;
            final newUrl =
                'https://huggingface.co/datasets/${op.targetRepo}/resolve/main/${encodeHfPath(op.newPath)}';
            files[idx] = existing.copyWith(
              id: op.isVaultTarget ? 'v:${op.newPath}' : op.newPath,
              filename: newName,
              path: op.newPath,
              downloadUrl: newUrl,
              thumbnailUrl: existing.isImage ? newUrl : existing.thumbnailUrl,
              extension: newExt,
              isVault: op.isVaultTarget,
            );
          }
        }
      }
    }
  }
}
