import 'package:flutter/material.dart';

import 'audio_catalog.dart';
import 'audio_controller.dart';

class AudioPlayerBar extends StatelessWidget {
  final AudioController audio;
  final VoidCallback onOpenSettings;
  const AudioPlayerBar({
    super.key,
    required this.audio,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    if (!audio.visible) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final chapter = audio.current;
    final title = chapter == null
        ? 'Listen'
        : '${chapter.bookName} ${chapter.chapter}';
    return Material(
      key: const Key('audio.player'),
      color: scheme.surfaceContainerHigh,
      elevation: 6,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(
                    key: const Key('audio.prev'),
                    tooltip: 'Previous chapter',
                    icon: const Icon(Icons.skip_previous),
                    onPressed: () => audio.skipChapter(-1),
                  ),
                  IconButton(
                    key: const Key('audio.playpause'),
                    tooltip: audio.status == AudioStatus.playing
                        ? 'Pause'
                        : 'Play',
                    icon: Icon(
                      audio.status == AudioStatus.playing
                          ? Icons.pause
                          : Icons.play_arrow,
                    ),
                    onPressed: audio.togglePlayPause,
                  ),
                  IconButton(
                    key: const Key('audio.next'),
                    tooltip: 'Next chapter',
                    icon: const Icon(Icons.skip_next),
                    onPressed: () => audio.skipChapter(1),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          [
                            audio.sourceLabel,
                            if (audio.currentVerse != null)
                              'verse ${audio.currentVerse}',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<double>(
                    key: const Key('audio.speed'),
                    tooltip: 'Playback speed',
                    initialValue: audio.speed,
                    onSelected: audio.setSpeed,
                    itemBuilder: (_) => [
                      for (final s in AudioController.speeds)
                        PopupMenuItem(value: s, child: Text('${s}x')),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text('${audio.speed}x'),
                    ),
                  ),
                  IconButton(
                    key: const Key('audio.settings'),
                    tooltip: 'Audio source and cache',
                    icon: const Icon(Icons.record_voice_over_outlined),
                    onPressed: onOpenSettings,
                  ),
                  IconButton(
                    key: const Key('audio.stop'),
                    tooltip: 'Stop',
                    icon: const Icon(Icons.close),
                    onPressed: () => audio.stop(),
                  ),
                ],
              ),
              if (audio.usingHuman)
                Slider(
                  key: const Key('audio.scrub'),
                  value: audio.duration.inMilliseconds == 0
                      ? 0
                      : (audio.position.inMilliseconds /
                                audio.duration.inMilliseconds)
                            .clamp(0.0, 1.0),
                  onChanged: audio.seekFraction,
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                  child: LinearProgressIndicator(
                    key: const Key('audio.verse-progress'),
                    value: _verseProgress(),
                  ),
                ),
              if (audio.note != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                  child: Text(
                    audio.note!,
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              if (audio.error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                  child: Text(
                    audio.error!,
                    style: TextStyle(fontSize: 12, color: scheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  double? _verseProgress() {
    final verses = audio.current?.verses;
    final verse = audio.currentVerse;
    if (verses == null || verses.isEmpty || verse == null) return null;
    final i = verses.indexWhere((v) => v.verse == verse);
    if (i < 0) return null;
    return (i + 1) / verses.length;
  }
}

Future<void> showAudioSettingsSheet({
  required BuildContext context,
  required AudioController audio,
  required bool bsbActive,
  String? versionCode,
}) async {
  await audio.refreshCacheSize();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      return AnimatedBuilder(
        animation: audio,
        builder: (ctx, _) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Audio',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      key: const Key('audio.source.auto'),
                      label: const Text('Auto'),
                      selected: audio.preference == AudioSourcePreference.auto,
                      onSelected: (_) =>
                          audio.setPreference(AudioSourcePreference.auto),
                    ),
                    ChoiceChip(
                      key: const Key('audio.source.human'),
                      label: const Text('Human narrator'),
                      selected: audio.preference == AudioSourcePreference.human,
                      onSelected: (_) =>
                          audio.setPreference(AudioSourcePreference.human),
                    ),
                    ChoiceChip(
                      key: const Key('audio.source.device'),
                      label: const Text('Device voice'),
                      selected:
                          audio.preference == AudioSourcePreference.device,
                      onSelected: (_) =>
                          audio.setPreference(AudioSourcePreference.device),
                    ),
                  ],
                ),
                if (bsbActive) ...[
                  const SizedBox(height: 12),
                  const Text('BSB narrator'),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final n in bsbNarrators)
                        ChoiceChip(
                          key: Key('audio.narrator.${n.id}'),
                          label: Text(n.name),
                          selected: audio.narratorId == n.id,
                          onSelected: (_) => audio.setNarrator(n.id),
                        ),
                    ],
                  ),
                ],
                if (versionCode != null &&
                    isWebClassicVersion(versionCode)) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'World English Bible Classic uses Winfred W. Henson’s public-domain recording, which says “Yahweh”. Deuterocanonical chapters, and any chapter that cannot be streamed or cached, are read with the device voice.',
                    key: Key('audio.webw-note'),
                  ),
                ] else if (versionCode != null &&
                    isWebBritishVersion(versionCode)) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'This World English Bible edition writes “the LORD” and uses the British Edition recording. If that chapter cannot be streamed or cached, the device voice reads this text.',
                    key: Key('audio.webbe-note'),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'Cached audio: ${AudioCacheLabel.of(audio.cacheBytes)}',
                  key: const Key('audio.cache-size'),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: const Key('audio.clear-cache'),
                    onPressed: () async {
                      await audio.clearCache();
                    },
                    child: const Text('Clear cached audio'),
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

class AudioCacheLabel {
  static String of(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
