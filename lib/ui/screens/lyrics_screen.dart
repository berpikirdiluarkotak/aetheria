import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/models/lyrics_model.dart';
import '../../core/models/track.dart';
import '../../core/utils/time_formatter.dart';
import '../../providers/app_providers.dart';
import '../widgets/ambient_mesh_background.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/lyric_share_card.dart';
import '../widgets/spring_pressable.dart';
import '../widgets/state_views.dart';

class LyricsScreen extends ConsumerStatefulWidget {
  final bool embedded;
  final VoidCallback? onClose;

  const LyricsScreen({
    super.key,
    this.embedded = false,
    this.onClose,
  });

  @override
  ConsumerState<LyricsScreen> createState() => _LyricsScreenState();
}

class _LyricsScreenState extends ConsumerState<LyricsScreen> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};
  String? _boundTrackId;
  int _boundLyricsHash = 0;
  int _lastActiveIdx = -1;
  bool _userScrolling = false;
  bool _syncMode = false;
  Timer? _resumeAutoScrollTimer;

  @override
  void dispose() {
    _resumeAutoScrollTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _onUserScrollStart() {
    if (!_userScrolling) {
      setState(() => _userScrolling = true);
    }
    _resumeAutoScrollTimer?.cancel();
    _resumeAutoScrollTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _userScrolling = false);
    });
  }

  void _scrollToActiveLine(int idx) {
    if (_userScrolling || _syncMode) return;
    if (idx < 0) {
      if (_scrollController.hasClients && _scrollController.offset > 20) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }
    final key = _lineKeys[idx];
    final ctx = key?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.30,
        duration: const Duration(milliseconds: 460),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _openVersionPicker(BuildContext context, Track track) async {
    showDialog<void>(
      context: context,
      builder: (ctx) => _LyricsVersionPickerDialog(track: track),
    );
  }

  @override
  Widget build(BuildContext context) {
    final playback = ref.watch(playbackProvider);
    final track = playback.currentTrack;
    final lyricsAsync = ref.watch(activeLyricsProvider);
    final settings = ref.watch(settingsProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final wide = MediaQuery.sizeOf(context).width >= 700;

    if (track == null) {
      return const AetheriaEmptyState(
        icon: Icons.lyrics_outlined,
        title: 'Belum Ada Lagu Diputar',
        description:
            'Putar lagu untuk menampilkan lirik tersinkronisasi dan terjemahan.',
      );
    }

    final body = Column(
      children: [
        if (!widget.embedded)
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Row(
                children: [
                  AetheriaArtworkImage(
                    url: track.thumbnailUrl,
                    localPath: track.localThumbnailPath,
                    size: 46,
                    borderRadius: 10,
                    fallbackTitle: track.title,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          track.artistDisplay,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  SpringPressable(
                    semanticLabel: 'Tutup tampilan lirik',
                    onPressed:
                        widget.onClose ?? () => Navigator.of(context).maybePop(),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: LiquidGlassSurface(
                        borderRadius: 22,
                        blurSigma: 18,
                        isElevated: false,
                        child: Icon(
                          Icons.close_rounded,
                          size: 20,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

        Expanded(
          child: lyricsAsync.when(
            loading: () => const AetheriaLoadingState(
              message: 'Mencari lirik tersinkronisasi & terjemahan...',
            ),
            error: (e, _) => AetheriaErrorState(
              title: 'Lirik belum tersedia',
              detail: e.toString(),
              onRetry: () =>
                  ref.read(activeLyricsProvider.notifier).refreshLyrics(),
            ),
            data: (lyrics) {
              if (lyrics == null || lyrics.lines.isEmpty) {
                return AetheriaEmptyState(
                  icon: Icons.music_note_outlined,
                  title: 'Instrumental / Lirik Tidak Tersedia',
                  description:
                      'Tidak ditemukan lirik untuk "${track.title}" pada penyedia YTM, LRCLIB, maupun NetEase.',
                  actionLabel: 'Cari Ulang',
                  onAction: () =>
                      ref.read(activeLyricsProvider.notifier).refreshLyrics(),
                );
              }

              if (track.id != _boundTrackId ||
                  identityHashCode(lyrics) != _boundLyricsHash) {
                _boundTrackId = track.id;
                _boundLyricsHash = identityHashCode(lyrics);
                _lineKeys.clear();
                _lastActiveIdx = -1;
              }

              final posMs = playback.position.inMilliseconds;
              final activeIdx = lyrics.activeLineIndexAt(posMs);
              if (activeIdx != _lastActiveIdx) {
                _lastActiveIdx = activeIdx;
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => _scrollToActiveLine(activeIdx),
                );
              }

              final firstVocalLine = lyrics.lines.cast<LyricLine?>().firstWhere(
                    (l) => l != null && !l.isInstrumental,
                    orElse: () => null,
                  );
              final inIntro = lyrics.isSynced &&
                  firstVocalLine != null &&
                  firstVocalLine.startTimeMs > 1500 &&
                  (posMs + lyrics.offsetMs) < firstVocalLine.startTimeMs;

              final durationDeltaSec = (track.durationMs > 0 &&
                      lyrics.matchedDurationMs != null)
                  ? ((track.durationMs - lyrics.matchedDurationMs!).abs() / 1000)
                      .round()
                  : 0;
              final showDurationHint = lyrics.isSynced &&
                  durationDeltaSec >= 5 &&
                  lyrics.offsetMs == 0 &&
                  !_syncMode;

              return Stack(
                children: [
                  Column(
                    children: [
                      if (_syncMode)
                        _LiveSyncToolbar(
                          lyrics: lyrics,
                          onAdjustMs: (delta) => ref
                              .read(activeLyricsProvider.notifier)
                              .adjustOffset(delta),
                          onReset: () => ref
                              .read(activeLyricsProvider.notifier)
                              .setExactOffset(0),
                          onPickVersion: () => _openVersionPicker(context, track),
                          onDone: () => setState(() => _syncMode = false),
                        )
                      else if (showDurationHint)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                          child: SpringPressable(
                            semanticLabel: 'Sinkronkan lirik',
                            onPressed: () => setState(() => _syncMode = true),
                            child: LiquidGlassSurface(
                              borderRadius: 16,
                              blurSigma: 18,
                              isElevated: false,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.sync_problem_rounded,
                                    size: 16,
                                    color: theme.colorScheme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Durasi audio berbeda ${durationDeltaSec}d dari lirik. Ketuk untuk sinkron cepat.',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Sinkronkan',
                                    style: theme.textTheme.labelMedium?.copyWith(
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      Expanded(
                        child: ShaderMask(
                          shaderCallback: (bounds) => const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.white,
                              Colors.white,
                              Colors.transparent,
                            ],
                            stops: [0.0, 0.04, 0.85, 1.0],
                          ).createShader(bounds),
                          blendMode: BlendMode.dstIn,
                          child: NotificationListener<ScrollNotification>(
                            onNotification: (notif) {
                              if (notif is UserScrollNotification) {
                                _onUserScrollStart();
                              }
                              return false;
                            },
                            child: ListView.builder(
                              controller: _scrollController,
                              padding: EdgeInsets.fromLTRB(
                                wide ? 28 : 22,
                                24,
                                wide ? 28 : 22,
                                136,
                              ),
                              itemCount: lyrics.lines.length + (inIntro ? 1 : 0),
                              itemBuilder: (context, rawIdx) {
                                if (inIntro && rawIdx == 0) {
                                  final leadMs = firstVocalLine.startTimeMs;
                                  final curEff =
                                      (posMs + lyrics.offsetMs).clamp(0, leadMs);
                                  return _InstrumentalIntroHeader(
                                    progress: leadMs > 0
                                        ? (curEff / leadMs).clamp(0.0, 1.0)
                                        : 0.0,
                                    remainingMs:
                                        (leadMs - curEff).clamp(0, leadMs),
                                    color: theme.colorScheme.onSurface,
                                  );
                                }
                                final idx = inIntro ? rawIdx - 1 : rawIdx;
                                final line = lyrics.lines[idx];
                                if (line.isInstrumental) {
                                  return const SizedBox.shrink();
                                }

                                final key = _lineKeys.putIfAbsent(
                                  idx,
                                  () => GlobalKey(),
                                );
                                final isActive =
                                    lyrics.isSynced && idx == activeIdx;
                                final isPast =
                                    lyrics.isSynced && activeIdx >= 0 && idx < activeIdx;

                                final prevEnd =
                                    idx > 0 ? lyrics.lines[idx - 1].endTimeMs : 0;
                                final gapMs = line.startTimeMs - prevEnd;
                                final showInterludeDots = lyrics.isSynced &&
                                    idx > 0 &&
                                    gapMs > 5000 &&
                                    (posMs + lyrics.offsetMs) >= prevEnd &&
                                    (posMs + lyrics.offsetMs) <
                                        line.startTimeMs;

                                return Column(
                                  key: key,
                                  crossAxisAlignment:
                                      line.voice == LyricVoice.secondary
                                          ? CrossAxisAlignment.end
                                          : CrossAxisAlignment.start,
                                  children: [
                                    if (showInterludeDots)
                                      _InstrumentalDots(
                                        progress: ((posMs +
                                                    lyrics.offsetMs -
                                                    prevEnd) /
                                                gapMs)
                                            .clamp(0.0, 1.0),
                                        color: theme.colorScheme.onSurface,
                                      ),
                                    _LyricLineTile(
                                      line: line,
                                      lyrics: lyrics,
                                      positionMs: posMs,
                                      isActive: isActive,
                                      isPast: isPast,
                                      syncHighlightHint: _syncMode,
                                      wide: wide,
                                      showRomanization:
                                          settings.romanizationEnabled,
                                      showTranslation:
                                          settings.translationEnabled,
                                      isDark: isDark,
                                      onTap: lyrics.isSynced
                                          ? () {
                                              if (_syncMode) {
                                                final exactOffset =
                                                    line.startTimeMs - posMs;
                                                ref
                                                    .read(activeLyricsProvider
                                                        .notifier)
                                                    .setExactOffset(exactOffset);
                                                setState(
                                                    () => _syncMode = false);
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                      'Lirik disinkronkan (${exactOffset >= 0 ? '+' : ''}${(exactOffset / 1000).toStringAsFixed(1)}s)',
                                                    ),
                                                    duration: const Duration(
                                                        seconds: 2),
                                                  ),
                                                );
                                                return;
                                              }
                                              setState(
                                                  () => _userScrolling = false);
                                              final seekMs = (line.startTimeMs -
                                                      lyrics.offsetMs)
                                                  .clamp(
                                                0,
                                                playback
                                                    .duration.inMilliseconds,
                                              );
                                              ref
                                                  .read(audioEngineProvider)
                                                  .seek(Duration(
                                                      milliseconds: seekMs));
                                            }
                                          : null,
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),

                  // Floating Translation, Sync & Share Pill
                  Positioned(
                    right: 16,
                    bottom: 16,
                    left: 16,
                    child: Align(
                      alignment: Alignment.bottomRight,
                      child: _FloatingLyricsControlsPill(
                        track: track,
                        lyrics: lyrics,
                        syncMode: _syncMode,
                        onToggleSyncMode: () =>
                            setState(() => _syncMode = !_syncMode),
                        onOpenVersions: () =>
                            _openVersionPicker(context, track),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );

    if (widget.embedded) return body;

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned.fill(
            child: AmbientMeshBackground(
              palette: track.palette,
              audioEnergy: playback.audioEnergy,
              isNowPlaying: true,
            ),
          ),
          body,
        ],
      ),
    );
  }
}

class _LyricLineTile extends StatelessWidget {
  final LyricLine line;
  final SyncedLyrics lyrics;
  final int positionMs;
  final bool isActive;
  final bool isPast;
  final bool syncHighlightHint;
  final bool wide;
  final bool showRomanization;
  final bool showTranslation;
  final bool isDark;
  final VoidCallback? onTap;

  const _LyricLineTile({
    required this.line,
    required this.lyrics,
    required this.positionMs,
    required this.isActive,
    required this.isPast,
    required this.syncHighlightHint,
    required this.wide,
    required this.showRomanization,
    required this.showTranslation,
    required this.isDark,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final baseFontSize = line.voice == LyricVoice.background
        ? (wide ? 22.0 : 18.0)
        : (wide ? 34.0 : 26.0);
    final activeInk = isDark ? Colors.white : const Color(0xFF141418);
    // Crisp readability without any Gaussian blur bug when idle or paused.
    final lineAlpha = !lyrics.isSynced
        ? 0.92
        : (isActive
            ? 1.0
            : (syncHighlightHint ? 0.88 : (isPast ? 0.42 : 0.62)));
    final lineColor = activeInk.withValues(alpha: lineAlpha);

    Widget textWidget;
    if (isActive && line.words.isNotEmpty) {
      textWidget = Text.rich(
        TextSpan(
          children: List.generate(line.words.length, (wi) {
            final word = line.words[wi];
            final prog = lyrics.wordProgressAt(line, wi, positionMs);
            final wordColor = Color.lerp(
              activeInk.withValues(alpha: 0.48),
              activeInk,
              prog,
            )!;
            return TextSpan(
              text: word.text,
              style: TextStyle(
                fontSize: baseFontSize,
                fontWeight: FontWeight.w800,
                height: 1.26,
                color: wordColor,
                shadows: prog > 0.35 && isDark
                    ? [
                        Shadow(
                          color: Colors.white.withValues(alpha: 0.36 * prog),
                          blurRadius: 12,
                        ),
                      ]
                    : null,
              ),
            );
          }),
        ),
        textAlign: line.voice == LyricVoice.secondary
            ? TextAlign.right
            : TextAlign.left,
      );
    } else {
      textWidget = AnimatedDefaultTextStyle(
        duration: const Duration(milliseconds: 220),
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: baseFontSize,
          fontWeight: isActive || !lyrics.isSynced
              ? FontWeight.w800
              : FontWeight.w700,
          height: 1.26,
          color: lineColor,
        ),
        child: Text(
          line.voice == LyricVoice.background ? '(${line.text})' : line.text,
          textAlign: line.voice == LyricVoice.secondary
              ? TextAlign.right
              : TextAlign.left,
        ),
      );
    }

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: syncHighlightHint
            ? const EdgeInsets.symmetric(horizontal: 10, vertical: 8)
            : const EdgeInsets.symmetric(vertical: 6),
        decoration: syncHighlightHint
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: activeInk.withValues(alpha: isActive ? 0.32 : 0.10),
                ),
                color: activeInk.withValues(alpha: isActive ? 0.08 : 0.03),
              )
            : null,
        child: Column(
          crossAxisAlignment: line.voice == LyricVoice.secondary
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            if (syncHighlightHint)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '${TimeFormatter.formatDuration(Duration(milliseconds: line.startTimeMs))} · Ketuk saat baris ini dinyanyikan',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: activeInk.withValues(alpha: 0.62),
                  ),
                ),
              ),
            textWidget,
            if (showRomanization &&
                line.romanized != null &&
                line.romanized!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  line.romanized!,
                  style: TextStyle(
                    fontSize: wide ? 16 : 14,
                    fontWeight: FontWeight.w500,
                    color: activeInk.withValues(alpha: isActive ? 0.82 : 0.50),
                  ),
                ),
              ),
            if (showTranslation &&
                line.translation != null &&
                line.translation!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  line.translation!,
                  style: TextStyle(
                    fontSize: wide ? 19 : 16,
                    fontWeight: FontWeight.w500,
                    color: activeInk.withValues(alpha: isActive ? 0.86 : 0.56),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _InstrumentalIntroHeader extends StatelessWidget {
  final double progress;
  final int remainingMs;
  final Color color;

  const _InstrumentalIntroHeader({
    required this.progress,
    required this.remainingMs,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final remSec = (remainingMs / 1000).ceil();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          _InstrumentalDots(progress: progress, color: color),
          const SizedBox(width: 8),
          Text(
            remSec > 0 ? 'Intro instrumen (${remSec}d)' : 'Intro instrumen',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color.withValues(alpha: 0.72),
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveSyncToolbar extends StatelessWidget {
  final SyncedLyrics lyrics;
  final ValueChanged<int> onAdjustMs;
  final VoidCallback onReset;
  final VoidCallback onPickVersion;
  final VoidCallback onDone;

  const _LiveSyncToolbar({
    required this.lyrics,
    required this.onAdjustMs,
    required this.onReset,
    required this.onPickVersion,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final offsetLabel =
        '${lyrics.offsetMs >= 0 ? '+' : ''}${(lyrics.offsetMs / 1000).toStringAsFixed(1)}s';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: LiquidGlassSurface(
        borderRadius: 18,
        blurSigma: 20,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.touch_app_rounded,
                    size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Ketuk baris yang sedang terdengar, atau geser manual ($offsetLabel)',
                    style: theme.textTheme.labelMedium,
                  ),
                ),
                TextButton(onPressed: onDone, child: const Text('Selesai')),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: () => onAdjustMs(-5000),
                  child: const Text('-5s (Tunda)'),
                ),
                OutlinedButton(
                  onPressed: () => onAdjustMs(-500),
                  child: const Text('-0.5s'),
                ),
                TextButton(onPressed: onReset, child: const Text('0.0s')),
                OutlinedButton(
                  onPressed: () => onAdjustMs(500),
                  child: const Text('+0.5s'),
                ),
                OutlinedButton(
                  onPressed: () => onAdjustMs(5000),
                  child: const Text('+5s (Majukan)'),
                ),
                FilledButton.tonalIcon(
                  onPressed: onPickVersion,
                  icon: const Icon(Icons.layers_outlined, size: 16),
                  label: const Text('Versi Lirik'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LyricsVersionPickerDialog extends ConsumerWidget {
  final Track track;

  const _LyricsVersionPickerDialog({required this.track});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AlertDialog(
      title: const Text('Pilih Versi Lirik'),
      content: SizedBox(
        width: 380,
        height: 300,
        child: FutureBuilder<List<SyncedLyrics>>(
          future: ref.read(lyricsEngineProvider).fetchCandidateVersions(track),
          builder: (ctx, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final list = snap.data ?? const [];
            if (list.isEmpty) {
              return const Center(
                child: Text('Tidak ada versi lirik alternatif ditemukan.'),
              );
            }
            return ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final cand = list[i];
                final durText = cand.matchedDurationMs != null
                    ? TimeFormatter.formatDuration(
                        Duration(milliseconds: cand.matchedDurationMs!),
                      )
                    : 'Durasi tidak diketahui';
                final preview = cand.lines
                    .where((l) => !l.isInstrumental)
                    .take(2)
                    .map((l) => l.text)
                    .join(' / ');
                return ListTile(
                  title: Text(
                    '${cand.provider.toUpperCase()} · $durText · ${cand.isSynced ? 'Synced' : 'Plain'}',
                  ),
                  subtitle: Text(
                    preview,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () {
                    ref
                        .read(activeLyricsProvider.notifier)
                        .applyCandidate(cand);
                    Navigator.of(ctx).pop();
                  },
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Tutup'),
        ),
      ],
    );
  }
}

class _InstrumentalDots extends StatelessWidget {
  final double progress;
  final Color color;

  const _InstrumentalDots({required this.progress, required this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(3, (i) {
          final threshold = (i + 1) / 3.0;
          final lit = progress >= threshold - 0.15;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: lit ? 10 : 8,
            height: lit ? 10 : 8,
            margin: const EdgeInsets.only(right: 7),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: lit ? 0.92 : 0.28),
            ),
          );
        }),
      ),
    );
  }
}

class _FloatingLyricsControlsPill extends ConsumerWidget {
  final Track track;
  final SyncedLyrics lyrics;
  final bool syncMode;
  final VoidCallback onToggleSyncMode;
  final VoidCallback onOpenVersions;

  const _FloatingLyricsControlsPill({
    required this.track,
    required this.lyrics,
    required this.syncMode,
    required this.onToggleSyncMode,
    required this.onOpenVersions,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final theme = Theme.of(context);
    final fg = theme.colorScheme.onSurface;

    return LiquidGlassSurface(
      borderRadius: 26,
      blurSigma: 24,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SpringPressable(
              semanticLabel: 'Aktifkan atau matikan terjemahan',
              onPressed: () => notifier.update(
                (s) => s.copyWith(translationEnabled: !s.translationEnabled),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  children: [
                    Icon(
                      Icons.translate_rounded,
                      size: 18,
                      color: settings.translationEnabled
                          ? theme.colorScheme.primary
                          : fg.withValues(alpha: 0.55),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      settings.translationTargetLang.toUpperCase(),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: settings.translationEnabled
                            ? fg
                            : fg.withValues(alpha: 0.55),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SpringPressable(
              semanticLabel: 'Aktifkan atau matikan romanisasi',
              onPressed: () => notifier.update(
                (s) => s.copyWith(romanizationEnabled: !s.romanizationEnabled),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text(
                  'Romaji',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: settings.romanizationEnabled
                        ? fg
                        : fg.withValues(alpha: 0.55),
                  ),
                ),
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Pilih bahasa terjemahan',
              onSelected: (lang) => notifier.update(
                (s) => s.copyWith(
                  translationEnabled: true,
                  translationTargetLang: lang,
                ),
              ),
              itemBuilder: (_) => AppConstants.translationLanguages.entries
                  .map((e) => PopupMenuItem(value: e.key, child: Text(e.value)))
                  .toList(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Icon(Icons.language_rounded, size: 18, color: fg),
              ),
            ),
            if (lyrics.isSynced) ...[
              SpringPressable(
                semanticLabel: 'Sinkronisasi lirik dan versi',
                onPressed: onToggleSyncMode,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    children: [
                      Icon(
                        Icons.sync_rounded,
                        size: 17,
                        color: syncMode
                            ? theme.colorScheme.primary
                            : fg.withValues(alpha: 0.78),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Sinkron',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: syncMode ? theme.colorScheme.primary : fg,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Tunda lirik 0.5 detik',
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                icon: Icon(Icons.remove_rounded, size: 16, color: fg),
                onPressed: () =>
                    ref.read(activeLyricsProvider.notifier).adjustOffset(-500),
              ),
              Text(
                '${lyrics.offsetMs >= 0 ? '+' : ''}${(lyrics.offsetMs / 1000).toStringAsFixed(1)}s',
                style: theme.textTheme.labelMedium,
              ),
              IconButton(
                tooltip: 'Majukan lirik 0.5 detik',
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                icon: Icon(Icons.add_rounded, size: 16, color: fg),
                onPressed: () =>
                    ref.read(activeLyricsProvider.notifier).adjustOffset(500),
              ),
            ],
            IconButton(
              tooltip: 'Pilih versi lirik',
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
              icon: Icon(Icons.layers_outlined, size: 17, color: fg),
              onPressed: onOpenVersions,
            ),
            SpringPressable(
              semanticLabel: 'Bagikan kartu lirik',
              onPressed: () => LyricShareCardSheet.show(
                context,
                track: track,
                lines: lyrics.lines,
                showTranslation: settings.translationEnabled,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Icon(Icons.ios_share_rounded, size: 18, color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
