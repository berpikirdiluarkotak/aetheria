import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/models/lyrics_model.dart';
import '../../core/models/track.dart';
import 'spring_pressable.dart';

/// Shareable Liquid Glass Lyric Card generator (PRD Section 3.2.3).
class LyricShareCardSheet extends StatefulWidget {
  final Track track;
  final List<LyricLine> availableLines;
  final bool showTranslation;

  const LyricShareCardSheet({
    super.key,
    required this.track,
    required this.availableLines,
    this.showTranslation = true,
  });

  static Future<void> show(
    BuildContext context, {
    required Track track,
    required List<LyricLine> lines,
    bool showTranslation = true,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => LyricShareCardSheet(
        track: track,
        availableLines: lines,
        showTranslation: showTranslation,
      ),
    );
  }

  @override
  State<LyricShareCardSheet> createState() => _LyricShareCardSheetState();
}

class _LyricShareCardSheetState extends State<LyricShareCardSheet> {
  final GlobalKey _cardKey = GlobalKey();
  final Set<int> _selectedIndices = {};
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    for (int i = 0; i < widget.availableLines.length && _selectedIndices.length < 2; i++) {
      if (widget.availableLines[i].text.trim().isNotEmpty) {
        _selectedIndices.add(i);
      }
    }
  }

  Future<void> _exportAndShare() async {
    if (_selectedIndices.isEmpty || _exporting) return;
    setState(() => _exporting = true);
    try {
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final bytes = byteData.buffer.asUint8List();

      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              mimeType: 'image/png',
              name: 'aetheria_lyric_${widget.track.id}.png',
            ),
          ],
          text: '${widget.track.title} - ${widget.track.artistDisplay} | Aetheria',
        ),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sorted = _selectedIndices.toList()..sort();
    final pal = widget.track.palette ?? TrackPalette.defaultDark;
    final theme = Theme.of(context);

    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.86,
        minChildSize: 0.6,
        maxChildSize: 0.95,
        builder: (context, scrollCtrl) {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Bagikan Kartu Lirik', style: theme.textTheme.titleLarge),
                          Text(
                            'Pilih 1 hingga 4 baris lirik (${_selectedIndices.length}/4)',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    FilledButton.icon(
                      onPressed:
                          _selectedIndices.isNotEmpty && !_exporting
                              ? _exportAndShare
                              : null,
                      icon: _exporting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.ios_share_rounded, size: 18),
                      label: const Text('Bagikan'),
                    ),
                  ],
                ),
              ),

              // Exportable Liquid Glass Card Preview
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: RepaintBoundary(
                  key: _cardKey,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          pal.primaryColor,
                          pal.secondaryColor,
                          pal.darkBaseColor,
                        ],
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.34),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: pal.primaryColor.withValues(alpha: 0.4),
                          blurRadius: 24,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            AetheriaArtworkImage(
                              url: widget.track.thumbnailUrl,
                              localPath: widget.track.localThumbnailPath,
                              size: 46,
                              borderRadius: 10,
                              fallbackTitle: widget.track.title,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Text(
                                    widget.track.artistDisplay,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Colors.white.withValues(alpha: 0.8),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        ...sorted.map((idx) {
                          final line = widget.availableLines[idx];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  line.text,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    height: 1.25,
                                    color: Colors.white,
                                  ),
                                ),
                                if (widget.showTranslation &&
                                    line.translation != null &&
                                    line.translation!.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      line.translation!,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: Colors.white.withValues(alpha: 0.78),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        }),
                        const SizedBox(height: 8),
                        Text(
                          'Aetheria',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.0,
                            color: Colors.white.withValues(alpha: 0.65),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 12),
              Expanded(
                child: ListView.builder(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: widget.availableLines.length,
                  itemBuilder: (context, idx) {
                    final line = widget.availableLines[idx];
                    if (line.text.trim().isEmpty) return const SizedBox.shrink();
                    final selected = _selectedIndices.contains(idx);
                    return CheckboxListTile(
                      value: selected,
                      title: Text(line.text),
                      subtitle: (widget.showTranslation &&
                              line.translation != null &&
                              line.translation!.isNotEmpty)
                          ? Text(line.translation!)
                          : null,
                      onChanged: (val) {
                        setState(() {
                          if (val == true && _selectedIndices.length < 4) {
                            _selectedIndices.add(idx);
                          } else {
                            _selectedIndices.remove(idx);
                          }
                        });
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
