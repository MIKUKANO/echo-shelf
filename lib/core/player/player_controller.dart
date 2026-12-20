import 'dart:async';
import 'dart:io';
import '../storage/audio_folders.dart';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/audiobook.dart';
import '../models/book_playback_settings.dart';
import '../models/chapter.dart';
import '../models/playback_state.dart';
import '../source/audio_source_provider.dart';
import 'audio_engine.dart';
import 'listening_sync.dart';

/// Sleep timer behavior options.
enum SleepTimerMode {
  off,
  duration,
  endOfChapter,
}

/// High-level playback state controller handling queue, resume memory, skip intro/outro, and sleep timer.
class PlayerController extends ChangeNotifier {
  static const seekStepPresets = [5, 10, 15, 30, 60];

  PlayerController({
    required AudioEngine engine,
    this.onSaveInterruptions,
    this.clock = DateTime.now,
    this.networkOffline,
    this.cachedArt,
    this.bufferTimeout = const Duration(seconds: 35),
    required AudioSourceProvider? Function(String sourceId) providerLookup,
    required PlaybackProgress? Function(String bookKey) loadProgress,
    required Future<void> Function(String bookKey, PlaybackProgress progress)
        saveProgress,
    required BookPlaybackSettings Function(String bookKey) loadBookSettings,
    required Future<void> Function(
      String bookKey,
      BookPlaybackSettings settings,
    ) saveBookSettings,
    String? Function(String bookKey, String chapterId)? cachedFileLookup,
    this.onCacheUnavailable,
    this.listeningSyncFor,
    Future<void> Function(
      Audiobook book,
      AudioChapter chapter,
      int chapterIndex,
      int positionMs,
    )? onHistoryUpdated,
    int initialRewindSeconds = 15,
    int initialForwardSeconds = 30,
    Future<void> Function(int rewindSec, int forwardSec)? onSaveSeekSteps,
  })  : _engine = engine,
        _providerLookup = providerLookup,
        _loadProgress = loadProgress,
        _saveProgress = saveProgress,
        _loadBookSettings = loadBookSettings,
        _saveBookSettings = saveBookSettings,
        _cachedFileLookup = cachedFileLookup,
        _onHistoryUpdated = onHistoryUpdated,
        _rewindSeconds = initialRewindSeconds.clamp(5, 120),
        _forwardSeconds = initialForwardSeconds.clamp(5, 120),
        _onSaveSeekSteps = onSaveSeekSteps {
    _engine.setSkipCallbacks(
      onSkipToNext: skipToNext,
      onSkipToPrevious: skipToPrevious,
    );
    _engineSub = _engine.stateStream.listen(_handleEngineSnapshot);
    if (engine is SystemQueueControls) {
      (engine as SystemQueueControls).setSystemSeek(seekTo);
    }
    if (engine is AudioCommandSource) {
      (engine as AudioCommandSource).setCommandHandler(_onCommand);
    }
  }

  final AudioEngine _engine;
  final AudioSourceProvider? Function(String sourceId) _providerLookup;
  final PlaybackProgress? Function(String bookKey) _loadProgress;
  final Future<void> Function(String bookKey, PlaybackProgress progress)
      _saveProgress;
  final BookPlaybackSettings Function(String bookKey) _loadBookSettings;
  final Future<void> Function(String bookKey, BookPlaybackSettings settings)
      _saveBookSettings;
  final String? Function(String bookKey, String chapterId)? _cachedFileLookup;
  final Future<void> Function(
    Audiobook book,
    AudioChapter chapter,
    int chapterIndex,
    int positionMs,
  )? _onHistoryUpdated;
  final Future<void> Function(int rewindSec, int forwardSec)? _onSaveSeekSteps;

  late final StreamSubscription<AudioEngineSnapshot> _engineSub;

  Audiobook? _currentBook;
  List<AudioChapter> _chapters = const [];
  int _currentIndex = 0;

  bool _isPlaying = false;
  bool _isBuffering = false;
  bool _isPlayingFromCache = false;
  Map<String, String>? _offlineFiles;
  bool get offlineOnly => _offlineFiles != null;
  String? _queueNotice;
  String? get queueNotice => _queueNotice;

  void attachCatalog(int load, List<AudioChapter> catalog) {
    if (_disposed ||
        load != _activeLoad ||
        !offlineOnly ||
        _needsReload ||
        _handlingCompletion ||
        _errorMessage != null ||
        _interrupted ||
        catalog.isEmpty) {
      return;
    }
    final index = catalog.indexWhere((c) => c.id == currentChapter?.id);
    if (index < 0 ||
        catalog[index].index != currentChapter?.index ||
        catalog[index].bookId != _currentBook?.id) {
      return;
    }
    // Keep every known cached chapter if a provider returned a partial page.
    final ids = catalog.map((c) => c.id).toSet();
    if (_chapters.any((c) => !ids.contains(c.id))) return;
    _chapters = List.of(catalog);
    _currentIndex = index;
    _offlineFiles = null;
    if (_engine is SystemQueueControls) {
      (_engine as SystemQueueControls)
          .updateNavigation(previous: hasPrevious, next: hasNext);
    }
    notifyListeners();
  }

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _speed = 1.0;
  int _skipIntroSec = 0;
  int _skipOutroSec = 0;
  PlaybackLoopMode _loopMode = PlaybackLoopMode.sequential;
  int _rewindSeconds;
  int _forwardSeconds;
  String? _errorMessage;

  SleepTimerMode _sleepMode = SleepTimerMode.off;
  Duration? _sleepRemaining;
  Timer? _sleepTimer;

  DateTime? _lastProgressPersistAt;
  bool _handlingCompletion = false;
  bool _disposed = false;
  int _loadToken = 0;
  int _activeLoad = 0;
  int get activeLoad => _activeLoad;
  bool _resolving = false;
  bool _loadingEngine = false;
  final Duration bufferTimeout;
  final Future<void> Function(bool resume, bool rewind)? onSaveInterruptions;
  final DateTime Function() clock;
  final bool Function()? networkOffline;
  final String? Function(Audiobook)? cachedArt;
  bool _resumeEnabled = true;
  bool _rewindEnabled = true;
  bool get resumeEnabled => _resumeEnabled;
  bool get rewindEnabled => _rewindEnabled;
  DateTime? _interruptedAt;

  Future<void> configureInterruptions(
      {required bool resume, required bool rewind, bool persist = true}) async {
    _resumeEnabled = resume;
    _rewindEnabled = rewind;
    if (!resume) _resumeLoad = null;
    notifyListeners();
    if (persist) await onSaveInterruptions?.call(resume, rewind);
  }

  bool _interrupted = false;
  bool _paused = false;
  int? _resumeLoad;
  Future<void>? _focusPause;
  bool get resumePending => _resumeLoad != null;
  bool get interrupted => _interrupted;

  Future<void> _onCommand(AudioCommand command) async {
    if (_disposed) return;
    switch (command) {
      case AudioCommand.interrupt:
        if (_interrupted) return;
        _interrupted = true;
        if (!hasActiveBook) return;
        // Never automatically start a book that was still resolving.
        final resume = _resumeEnabled &&
            _isPlaying &&
            !_paused &&
            _errorMessage == null &&
            !_handlingCompletion;
        final pausing = _focusPause = _pausePlayback();
        if (resume) {
          _resumeLoad = _activeLoad;
          _interruptedAt = clock();
        }
        notifyListeners();
        await pausing;
      case AudioCommand.regain:
        if (!_interrupted) return;
        final pausing = _focusPause;
        try {
          await pausing;
        } catch (_) {
          _resumeLoad = null;
        }
        if (_disposed || !_interrupted || pausing != _focusPause) return;
        _interrupted = false;
        _focusPause = null;
        final resume = _resumeLoad == _activeLoad && _errorMessage == null;
        _resumeLoad = null;
        final started = _interruptedAt;
        _interruptedAt = null;
        final token = _loadToken;
        notifyListeners();
        if (!resume) return;
        // Only rewind once on an actual resume. A seek during the call wins.
        if (_rewindEnabled &&
            started != null &&
            clock().difference(started) >= const Duration(minutes: 1)) {
          final floor = Duration(seconds: _skipIntroSec);
          final target = _position - const Duration(seconds: 3);
          if (_position > floor) {
            await seekTo(target < floor ? floor : target);
          }
        }
        if (!_disposed &&
            token == _loadToken &&
            !_interrupted &&
            _errorMessage == null) {
          await _resumePlayback();
        }
      case AudioCommand.loss:
      case AudioCommand.unplug:
      case AudioCommand.pause:
        if (command == AudioCommand.loss) {
          _interrupted = false;
          _focusPause = null;
        }
        if (hasActiveBook) await _pausePlayback();
      case AudioCommand.stop:
        _resumeLoad = null;
        if (hasActiveBook) {
          await _cancelPlaybackLoad();
        } else {
          await _engine.stop();
        }
      case AudioCommand.play:
        if (hasActiveBook &&
            !_interrupted &&
            !_loadingEngine &&
            !_resolving &&
            !_isPlaying) {
          await _resumePlayback();
        }
    }
  }

  bool _needsReload = false;
  bool _retrying = false;
  bool get retrying => _retrying;
  Timer? _stall;
  Timer? _recoveryTimer;
  int _recoveryAttempts = 0;
  Completer<void>? _cancelLoad;

  void _invalidateLoad() {
    _stall?.cancel();
    _stall = null;
    _recoveryTimer?.cancel();
    _recoveryTimer = null;
    _retrying = false;
    _cancelLoad?.complete();
    _cancelLoad = null;
  }

  Future<AudioStreamSource> _resolve(
      AudioSourceProvider provider, AudioChapter chapter, int token) async {
    const maxAttempts = 5;
    for (var attempt = 0;; attempt++) {
      try {
        final resolved = await provider.resolveStream(chapter);
        _retrying = false;
        return resolved;
      } catch (error) {
        final transient = error is SocketException ||
            error is TimeoutException ||
            error is http.ClientException ||
            error is TemporarySourceException;
        if (_disposed || token != _loadToken || !transient) rethrow;
        if (attempt >= maxAttempts - 1) rethrow;

        _retrying = true;
        notifyListeners();
        const backoffSeconds = [1, 2, 4, 8];
        final seconds = backoffSeconds[attempt.clamp(0, 3)];
        final wait = Future<void>.delayed(Duration(seconds: seconds));
        final cancel = _cancelLoad?.future;
        if (cancel == null) {
          await wait;
        } else {
          await Future.any<void>([wait, cancel]);
        }
        if (_disposed || token != _loadToken) rethrow;
      }
    }
  }

  void _schedulePlaybackRecovery() {
    if (_disposed ||
        _paused ||
        _interrupted ||
        _isPlayingFromCache ||
        offlineOnly ||
        _recoveryTimer != null ||
        _recoveryAttempts >= 3 ||
        networkOffline?.call() == true) {
      return;
    }
    final token = _loadToken;
    final delay = Duration(seconds: [2, 5, 10][_recoveryAttempts]);
    _recoveryAttempts++;
    _retrying = true;
    _errorMessage = '网络不佳，正在重试…';
    notifyListeners();
    _recoveryTimer = Timer(delay, () async {
      _recoveryTimer = null;
      if (_disposed || token != _loadToken || _paused || _interrupted) return;
      await _loadCurrentChapter(initialPosition: _position);
      if (_errorMessage == null) {
        _recoveryAttempts = 0;
        _retrying = false;
        notifyListeners();
      } else {
        _schedulePlaybackRecovery();
      }
    });
  }

  Future<void> _cancelPlaybackLoad({String? message}) async {
    _activeLoad = ++_loadToken;
    _invalidateLoad();
    _sync?.finish();
    _sync = null;
    _resolving = _loadingEngine = _isPlaying = _isBuffering = false;
    _needsReload = true;
    _errorMessage = message;
    final stopping = _engine.stop();
    notifyListeners();
    await Future.wait([stopping, _persistCurrentProgress(force: true)]);
  }

  void _watchBuffer() {
    if (!_isBuffering || !_isPlaying || _loadingEngine) {
      _stall?.cancel();
      _stall = null;
      return;
    }
    _stall ??= Timer(bufferTimeout, () {
      if (!_disposed && _isBuffering && _isPlaying) {
        unawaited(_cancelPlaybackLoad(message: '缓冲超时，点击从当前位置重试'));
      }
    });
  }

  final void Function(String)? onCacheUnavailable;
  final ListeningSync? Function(String sourceId)? listeningSyncFor;
  ListeningSync? _sync;

  void refreshListeningSync(String sourceId) {
    final book = _currentBook;
    final chapter = currentChapter;
    if (book == null || chapter == null || book.sourceId != sourceId) return;
    _sync = offlineOnly ? null : listeningSyncFor?.call(sourceId);
    _sync?.start(book, chapter, _position);
  }

  Audiobook? get currentBook => _currentBook;
  List<AudioChapter> get chapters => List.unmodifiable(_chapters);
  int get currentIndex => _currentIndex;
  AudioChapter? get currentChapter =>
      (_currentIndex >= 0 && _currentIndex < _chapters.length)
          ? _chapters[_currentIndex]
          : null;

  bool get hasActiveBook => _currentBook != null && currentChapter != null;
  bool get isPlaying => _isPlaying;
  bool get isBuffering => _isBuffering;
  bool get isPlayingFromCache => _isPlayingFromCache;
  Duration get position => _position;
  Duration get duration => _duration;
  double get speed => _speed;
  int get skipIntroSec => _skipIntroSec;
  int get skipOutroSec => _skipOutroSec;
  PlaybackLoopMode get loopMode => _loopMode;
  int get rewindSeconds => _rewindSeconds;
  int get forwardSeconds => _forwardSeconds;
  SleepTimerMode get sleepMode => _sleepMode;
  Duration? get sleepRemaining => _sleepRemaining;
  String? get errorMessage => _errorMessage;

  bool get hasPrevious => _currentIndex > 0;
  bool get hasNext => _currentIndex + 1 < _chapters.length;

  static String bookKeyFor(String sourceId, String bookId) =>
      '$sourceId::$bookId';

  Future<void> playBook(
    Audiobook book,
    List<AudioChapter> chapters, {
    int? startIndex,
    bool resumeSavedProgress = true,
    Map<String, String>? offlineFiles,
  }) async {
    if (chapters.isEmpty) {
      _errorMessage = '当前书籍没有可播放的章节';
      notifyListeners();
      return;
    }

    final key = bookKeyFor(book.sourceId, book.id);
    var settings = _loadBookSettings(key);
    final applyDefaults = settings.skipIntroSec == 0 &&
        settings.skipOutroSec == 0 &&
        (book.defaultSkipIntroSec > 0 || book.defaultSkipOutroSec > 0);
    if (applyDefaults) {
      settings = settings.copyWith(
          skipIntroSec: book.defaultSkipIntroSec,
          skipOutroSec: book.defaultSkipOutroSec);
    }
    final savedProgress = _loadProgress(key);

    var targetIndex = startIndex ?? 0;
    var initialPosition = Duration(seconds: settings.skipIntroSec);

    if (resumeSavedProgress && savedProgress != null) {
      final savedIdx =
          chapters.indexWhere((c) => c.id == savedProgress.chapterId);
      if (startIndex == null && savedIdx >= 0) {
        targetIndex = savedIdx;
        if (savedProgress.positionMs > 0) {
          initialPosition = Duration(milliseconds: savedProgress.positionMs);
        }
      } else if (startIndex != null &&
          savedIdx == startIndex &&
          savedProgress.positionMs > 0) {
        initialPosition = Duration(milliseconds: savedProgress.positionMs);
      }
    }

    _offlineFiles = offlineFiles;
    _currentBook = book;
    _chapters = List<AudioChapter>.from(chapters);
    _currentIndex = targetIndex.clamp(0, _chapters.length - 1);
    _speed = settings.speed;
    _skipIntroSec = settings.skipIntroSec;
    _skipOutroSec = settings.skipOutroSec;
    _loopMode = settings.loopMode;
    _errorMessage = null;

    await Future.wait([
      _loadCurrentChapter(initialPosition: initialPosition),
      if (applyDefaults) _saveBookSettings(key, settings),
    ]);
  }

  Future<void> _loadCurrentChapter({
    Duration initialPosition = Duration.zero,
  }) async {
    final book = _currentBook;
    final chapter = currentChapter;
    if (book == null || chapter == null) return;

    final bookKey = bookKeyFor(book.sourceId, book.id);
    _sync?.finish();
    _sync = null;
    final token = ++_loadToken;
    _activeLoad = token;
    _queueNotice = null;
    _invalidateLoad();
    _needsReload = false;
    _resumeLoad = null;
    _paused = false;
    final priorLoad = _loadingEngine;
    _resolving = true;
    _loadingEngine = false;
    final wasPlaying = _isPlaying;
    _isPlaying = false;
    final cachedPath = offlineOnly
        ? _offlineFiles![chapter.id]
        : _cachedFileLookup?.call(bookKey, chapter.id);
    final hasValidCache = cachedPath != null &&
        cachedPath.isNotEmpty &&
        (AudioFolders.document(cachedPath) || File(cachedPath).existsSync());

    // A missing file or provider must not inherit the previous chapter's end.
    _handlingCompletion = false;
    _isPlayingFromCache = hasValidCache;
    _position = initialPosition;
    _duration =
        Duration(milliseconds: chapter.durationMs > 0 ? chapter.durationMs : 0);

    if (_interrupted) {
      await _cancelPlaybackLoad();
      return;
    }
    if (offlineOnly && !hasValidCache) {
      _resolving = false;
      _errorMessage = '本地音频文件已不存在';
      unawaited(_engine.stop());
      _isBuffering = false;
      notifyListeners();
      return;
    }
    final provider = hasValidCache ? null : _providerLookup(book.sourceId);
    if (!hasValidCache &&
        networkOffline?.call() == true &&
        provider?.manifest.type == 'api_json') {
      _resolving = false;
      _isBuffering = false;
      _needsReload = true;
      _errorMessage = '当前离线，本章未缓存';
      unawaited(_engine.stop());
      notifyListeners();
      return;
    }
    if (!hasValidCache && provider == null) {
      _resolving = false;
      _isBuffering = false;
      _errorMessage = '请先安装对应音源';
      unawaited(_engine.stop());
      notifyListeners();
      return;
    }

    final cancel = _cancelLoad = Completer<void>();
    _isBuffering = true;
    _errorMessage = null;
    notifyListeners();

    try {
      if (priorLoad) {
        await _engine.stop();
      } else if (wasPlaying) {
        await _engine.pause();
      }
      if (token != _loadToken || _disposed) return;
      final streamSource = hasValidCache
          ? AudioStreamSource(url: cachedPath, isLocalFile: true)
          : await Future.any<AudioStreamSource?>([
              _resolve(provider!, chapter, token),
              cancel.future.then((_) => null),
            ]).timeout(const Duration(seconds: 90));
      if (token != _loadToken || _disposed || streamSource == null) return;
      if (streamSource.url.trim().isEmpty) {
        throw StateError('音频流地址为空');
      }

      _resolving = false;
      _loadingEngine = true;
      refreshListeningSync(book.sourceId);
      await Future.any<void>([
        cancel.future,
        _engine.loadAndPlay(
          streamSource,
          meta: AudioTrackMeta(
            loadId: token,
            id: '$bookKey::${chapter.id}',
            album: book.title,
            title: chapter.title,
            artist: book.narrator.isNotEmpty ? book.narrator : book.author,
            hasPrevious: hasPrevious,
            hasNext: hasNext,
            artUri: cachedArt?.call(book) ??
                ((offlineOnly || networkOffline?.call() == true) &&
                        book.coverUrl.startsWith('http')
                    ? ''
                    : book.coverUrl),
            duration: _duration,
          ),
          initialPosition: initialPosition,
          speed: _speed,
        )
      ]).timeout(bufferTimeout);
      if (token != _loadToken || _disposed) return;
      _loadingEngine = false;
      _recoveryAttempts = 0;
      _retrying = false;
      _watchBuffer();
      await _persistCurrentProgress(force: true);
    } catch (err) {
      if (token != _loadToken || _disposed) return;
      if (err is TimeoutException) {
        await _cancelPlaybackLoad(message: '加载超时，点击从当前位置重试');
        return;
      }
      _resolving = false;
      _loadingEngine = false;
      _isBuffering = false;
      _isPlaying = false;
      if (hasValidCache && AudioFolders.document(cachedPath)) {
        onCacheUnavailable?.call(cachedPath);
        _errorMessage = '无法读取缓存，请重新授权文件夹或重新下载';
      } else {
        _errorMessage = switch (err) {
          StateError() => err.message,
          SourceAuthExpiredException() => err.message,
          SocketException() ||
          http.ClientException() ||
          TemporarySourceException() =>
            '网络连接中断，点击从当前位置重试',
          _ => '加载失败，请检查网络或音源登录状态',
        };
      }
      notifyListeners();
    }
  }

  Future<void> togglePlayPause() async {
    if (!hasActiveBook) return;
    if (_interrupted) {
      _resumeLoad = resumePending || _errorMessage != null ? null : _activeLoad;
      notifyListeners();
      return;
    }
    if (_isPlaying || _isBuffering || _resolving || _loadingEngine) {
      await _pausePlayback();
    } else {
      await _resumePlayback();
    }
  }

  Future<void> _pausePlayback() async {
    _resumeLoad = null;
    _interruptedAt = null;
    _paused = true;
    if (_resolving || _loadingEngine || _isBuffering) {
      await _cancelPlaybackLoad();
      return;
    }
    ++_loadToken;
    _isPlaying = false;
    notifyListeners();
    await Future.wait([_engine.pause(), _persistCurrentProgress(force: true)]);
  }

  Future<void> _resumePlayback() async {
    if (_disposed || _interrupted) return;
    _paused = false;
    _queueNotice = null;
    if (_errorMessage != null || _needsReload) {
      await _loadCurrentChapter(initialPosition: _position);
    } else {
      await _engine.play();
    }
  }

  Future<void> seekTo(Duration target) async {
    if (!hasActiveBook || _resolving || _loadingEngine) return;
    var clamped = target;
    if (clamped < Duration.zero) {
      clamped = Duration.zero;
    }
    if (_duration > Duration.zero && clamped > _duration) {
      clamped = _duration;
    }
    _interruptedAt = null;
    _position = clamped;
    _sync?.seek(clamped);
    notifyListeners();
    if (!_needsReload) await _engine.seek(clamped);
    await _persistCurrentProgress(force: true);
  }

  Future<void> seekRelative(Duration delta) async {
    await seekTo(_position + delta);
  }

  Future<void> skipToNext() => jumpToChapter(_currentIndex + 1);
  Future<void> skipToPrevious() => jumpToChapter(_currentIndex - 1);

  Future<void> jumpToChapter(int index) async {
    if (index < 0 || index >= _chapters.length) return;
    final token = ++_loadToken;
    if (!_resolving && !_loadingEngine) {
      await _persistCurrentProgress(force: true);
    }
    if (_disposed || token != _loadToken) return;
    _currentIndex = index;
    await _loadCurrentChapter(
        initialPosition: Duration(seconds: _skipIntroSec));
  }

  /// Reloads the current chapter stream (e.g., after switching quality) while preserving position.
  Future<void> reloadCurrentChapter({bool keepPosition = true}) async {
    if (!hasActiveBook) return;
    final resumePos =
        keepPosition ? _position : Duration(seconds: _skipIntroSec);
    final token = _loadToken;
    await _persistCurrentProgress(force: true);
    if (!_disposed && token == _loadToken) {
      await _loadCurrentChapter(initialPosition: resumePos);
    }
  }

  Future<void> setSpeed(double newSpeed) async {
    final clamped = newSpeed.clamp(0.5, 3.0).toDouble();
    _speed = clamped;
    notifyListeners();
    await _engine.setSpeed(clamped);
    await _saveCurrentBookSettings();
  }

  Future<void> updateSkipSettings({int? introSec, int? outroSec}) async {
    if (introSec != null) {
      _skipIntroSec = introSec.clamp(0, 600);
    }
    if (outroSec != null) {
      _skipOutroSec = outroSec.clamp(0, 600);
    }
    notifyListeners();
    await _saveCurrentBookSettings();
  }

  Future<void> setLoopMode(PlaybackLoopMode mode) async {
    _loopMode = mode;
    notifyListeners();
    await _saveCurrentBookSettings();
  }

  Future<void> setSeekSteps({int? rewindSec, int? forwardSec}) async {
    if (rewindSec != null) {
      _rewindSeconds = rewindSec.clamp(5, 120);
    }
    if (forwardSec != null) {
      _forwardSeconds = forwardSec.clamp(5, 120);
    }
    notifyListeners();
    final engine = _engine;
    if (engine is SystemSeekSteps) {
      (engine as SystemSeekSteps)
          .configureSeekSteps(_rewindSeconds, _forwardSeconds);
    }
    await _onSaveSeekSteps?.call(_rewindSeconds, _forwardSeconds);
  }

  void setSleepTimer(Duration duration) {
    cancelSleepTimer(notify: false);
    if (duration <= Duration.zero) {
      notifyListeners();
      return;
    }
    _sleepMode = SleepTimerMode.duration;
    _sleepRemaining = duration;
    final deadline = DateTime.now().add(duration);
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final remaining = _sleepRemaining;
      if (remaining == null) {
        timer.cancel();
        return;
      }
      final next = deadline.difference(DateTime.now());
      if (next <= Duration.zero) {
        cancelSleepTimer(notify: false);
        unawaited(_pausePlayback());
        notifyListeners();
      } else {
        _sleepRemaining = next;
        notifyListeners();
      }
    });
    notifyListeners();
  }

  void setSleepEndOfChapter() {
    cancelSleepTimer(notify: false);
    _sleepMode = SleepTimerMode.endOfChapter;
    _sleepRemaining = null;
    notifyListeners();
  }

  void cancelSleepTimer({bool notify = true}) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepMode = SleepTimerMode.off;
    _sleepRemaining = null;
    if (notify) {
      notifyListeners();
    }
  }

  Future<void> _saveCurrentBookSettings() async {
    final book = _currentBook;
    if (book == null) return;
    final key = bookKeyFor(book.sourceId, book.id);
    await _saveBookSettings(
      key,
      BookPlaybackSettings(
        skipIntroSec: _skipIntroSec,
        skipOutroSec: _skipOutroSec,
        speed: _speed,
        loopMode: _loopMode,
      ),
    );
  }

  Future<void> _persistCurrentProgress({bool force = false}) async {
    final book = _currentBook;
    final chapter = currentChapter;
    if (book == null || chapter == null) return;

    final now = DateTime.now();
    if (!force &&
        _lastProgressPersistAt != null &&
        now.difference(_lastProgressPersistAt!) < const Duration(seconds: 5)) {
      return;
    }

    _lastProgressPersistAt = now;
    final key = bookKeyFor(book.sourceId, book.id);
    final index = offlineOnly ? chapter.index : _currentIndex;
    final millis = _position.inMilliseconds;
    await _saveProgress(
      key,
      PlaybackProgress(
        bookId: book.id,
        chapterId: chapter.id,
        positionMs: _position.inMilliseconds,
        speed: _speed,
        updatedAt: now,
      ),
    );
    await _onHistoryUpdated?.call(
      book,
      chapter,
      index,
      millis,
    );
  }

  void _handleEngineSnapshot(AudioEngineSnapshot snapshot) {
    if (_disposed || _needsReload || _resolving || !hasActiveBook) return;
    if (snapshot.loadId != null && snapshot.loadId != _activeLoad) return;
    if (_loadingEngine && (snapshot.completed || snapshot.buffering)) return;
    if ((_paused || _interrupted) && (snapshot.playing || snapshot.completed)) {
      return;
    }
    _sync?.observe(snapshot);
    final paused = _isPlaying && !snapshot.playing;
    _isPlaying = snapshot.playing;
    _isBuffering = snapshot.buffering && snapshot.playing;
    _watchBuffer();
    // A paused platform can emit the previous position after a user seek.
    if (!_paused && !_interrupted) _position = snapshot.position;
    if (snapshot.duration > Duration.zero) {
      _duration = snapshot.duration;
    }
    _speed = snapshot.speed;
    if (snapshot.errorMessage != null) {
      _resumeLoad = null;
      _errorMessage = snapshot.errorMessage;
      _schedulePlaybackRecovery();
    }

    if (!_loadingEngine) unawaited(_persistCurrentProgress(force: paused));

    if (_handlingCompletion &&
        !snapshot.completed &&
        snapshot.playing &&
        _position < _duration - Duration(seconds: _skipOutroSec)) {
      _handlingCompletion = false;
    }
    final hitOutroSkip = _isPlaying &&
        _skipOutroSec > 0 &&
        _duration > Duration(seconds: _skipOutroSec + 5) &&
        _position >= _duration - Duration(seconds: _skipOutroSec);

    if (!_loadingEngine &&
        (snapshot.completed || hitOutroSkip) &&
        !_handlingCompletion) {
      _handlingCompletion = true;
      unawaited(_onChapterEnded());
      return;
    }

    notifyListeners();
  }

  Future<void> _onChapterEnded() async {
    if (_sleepMode == SleepTimerMode.endOfChapter) {
      cancelSleepTimer(notify: false);
      await _engine.pause();
      await _persistCurrentProgress(force: true);
      notifyListeners();
      return;
    }

    if (_loopMode == PlaybackLoopMode.repeatOne) {
      _handlingCompletion = false;
      final intro = Duration(seconds: _skipIntroSec);
      _sync?.seek(intro);
      final token = _loadToken;
      await _engine.seek(intro);
      if (_disposed || token != _loadToken || _interrupted || _paused) return;
      await _engine.play();
      _position = intro;
      await _persistCurrentProgress(force: true);
      notifyListeners();
      return;
    }

    if (_loopMode == PlaybackLoopMode.stopAfterChapter) {
      await _engine.pause();
      await _persistCurrentProgress(force: true);
      notifyListeners();
      return;
    }

    if (offlineOnly) {
      final next = currentChapter!.index + 1;
      if ((hasNext && _chapters[_currentIndex + 1].index != next) ||
          (!hasNext && _currentBook!.totalChapters > next)) {
        _queueNotice = '第${next + 1}章未缓存，已暂停连播';
        await _pausePlayback();
        return;
      }
    }
    if (hasNext) {
      await skipToNext();
    } else {
      await _engine.pause();
      await _persistCurrentProgress(force: true);
      notifyListeners();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_engine is SystemQueueControls) {
      (_engine as SystemQueueControls).setSystemSeek(null);
    }
    if (_engine is AudioCommandSource) {
      (_engine as AudioCommandSource).setCommandHandler(null);
    }
    _invalidateLoad();
    _sync?.finish();
    _sleepTimer?.cancel();
    unawaited(_persistCurrentProgress(force: true));
    unawaited(_engineSub.cancel());
    unawaited(_engine.dispose());
    super.dispose();
  }
}
