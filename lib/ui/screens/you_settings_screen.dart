import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/models/download_task.dart';
import '../../core/models/user_settings.dart';
import '../../core/utils/platform_capabilities.dart';
import '../../core/utils/time_formatter.dart';
import '../../data/services/progress_sync_service.dart';
import '../../providers/app_providers.dart';
import '../widgets/eq_bottom_sheet.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/ytm_login_dialog.dart';

/// Account Sync, Theme, Liquid Glass Performance, Offline Storage & Translation Settings ("Kamu").
class YouSettingsScreen extends ConsumerWidget {
  final double bottomContentPadding;

  const YouSettingsScreen({super.key, this.bottomContentPadding = 160});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final auth = ref.watch(authProvider);
    final dm = ref.read(downloadManagerProvider);
    final storage = dm.getStorageReport();
    final theme = Theme.of(context);

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.fromLTRB(20, 18, 20, bottomContentPadding),
        children: [
          Text('Kamu & Pengaturan', style: theme.textTheme.displaySmall),
          const SizedBox(height: 16),

          // Email Progress Link & Auto-Save Card
          const _EmailProgressCard(),
          const SizedBox(height: 14),

          // YouTube Music Account Card
          LiquidGlassSurface(
            borderRadius: 22,
            blurSigma: 22,
            isElevated: false,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  child: Icon(
                    auth.isLoggedIn
                        ? Icons.verified_user_rounded
                        : Icons.person_outline_rounded,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        auth.isLoggedIn
                            ? (auth.accountName ?? 'Akun YouTube Music')
                            : 'Mode Tamu (Guest)',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        auth.isLoggedIn
                            ? 'Sinkronisasi dua arah aktif'
                            : 'Hubungkan akun Google untuk sinkronisasi playlist & lagu disukai',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (auth.isLoggedIn)
                  OutlinedButton(
                    onPressed: () => ref.read(authProvider.notifier).signOut(),
                    child: const Text('Putuskan'),
                  )
                else
                  FilledButton(
                    onPressed: () => YtmLoginDialog.show(context),
                    child: const Text('Masuk'),
                  ),
              ],
            ),
          ),

          const SizedBox(height: 22),
          Text('Tampilan & Liquid Glass', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          SegmentedButton<AppThemePreference>(
            segments: const [
              ButtonSegment(value: AppThemePreference.system, label: Text('Sistem')),
              ButtonSegment(value: AppThemePreference.light, label: Text('Terang')),
              ButtonSegment(value: AppThemePreference.dark, label: Text('Gelap')),
            ],
            selected: {settings.themePreference},
            onSelectionChanged: (s) =>
                notifier.update((u) => u.copyWith(themePreference: s.first)),
          ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tier Performa Liquid Glass'),
            subtitle: const Text('Atur intensitas blur & pembiasan shader'),
            trailing: DropdownButton<PerformanceTierPreference>(
              value: settings.performanceTier,
              onChanged: (v) {
                if (v != null) {
                  notifier.update((u) => u.copyWith(performanceTier: v));
                }
              },
              items: const [
                DropdownMenuItem(
                  value: PerformanceTierPreference.auto,
                  child: Text('Otomatis'),
                ),
                DropdownMenuItem(
                  value: PerformanceTierPreference.ultra,
                  child: Text('Ultra (120Hz Shader)'),
                ),
                DropdownMenuItem(
                  value: PerformanceTierPreference.balanced,
                  child: Text('Seimbang'),
                ),
                DropdownMenuItem(
                  value: PerformanceTierPreference.lite,
                  child: Text('Ringan (Solid)'),
                ),
              ],
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Kurangi Transparansi (Aksesibilitas)'),
            value: settings.reduceTransparency,
            onChanged: (v) =>
                notifier.update((u) => u.copyWith(reduceTransparency: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Kurangi Gerakan Animasi'),
            value: settings.reduceMotion,
            onChanged: (v) =>
                notifier.update((u) => u.copyWith(reduceMotion: v)),
          ),

          const Divider(height: 28),
          Text('Audio & Pemutaran', style: theme.textTheme.titleLarge),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.equalizer_rounded),
            title: const Text('Equalizer 10-Band, Spatial & Crossfade'),
            subtitle: Text(
              'Preset: ${settings.effectiveEqPreset.name} · Crossfade ${settings.crossfadeSeconds}s',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => AudioEqualizerSheet.show(context),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Kualitas Streaming'),
            trailing: DropdownButton<QualityProfile>(
              value: settings.streamQuality,
              onChanged: (v) {
                if (v != null) {
                  notifier.update((u) => u.copyWith(streamQuality: v));
                }
              },
              items: QualityProfile.values
                  .map((q) => DropdownMenuItem(
                        value: q,
                        child: Text('${q.label} (${q.codecDescription})'),
                      ))
                  .toList(),
            ),
          ),

          const Divider(height: 28),
          Text('Lirik & Terjemahan', style: theme.textTheme.titleLarge),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Terjemahan Lirik Otomatis'),
            value: settings.translationEnabled,
            onChanged: (v) =>
                notifier.update((u) => u.copyWith(translationEnabled: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Romanisasi Aksara Non-Latin'),
            subtitle: const Text('Jepang, Korea, Mandarin, Rusia, Arab'),
            value: settings.romanizationEnabled,
            onChanged: (v) =>
                notifier.update((u) => u.copyWith(romanizationEnabled: v)),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Bahasa Target Terjemahan'),
            trailing: DropdownButton<String>(
              value: AppConstants.translationLanguages
                      .containsKey(settings.translationTargetLang)
                  ? settings.translationTargetLang
                  : 'id',
              onChanged: (v) {
                if (v != null) {
                  notifier.update((u) => u.copyWith(translationTargetLang: v));
                }
              },
              items: AppConstants.translationLanguages.entries
                  .map((e) => DropdownMenuItem(
                        value: e.key,
                        child: Text(e.value),
                      ))
                  .toList(),
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mesin Terjemahan'),
            trailing: DropdownButton<TranslationBackend>(
              value: settings.translationBackend,
              onChanged: (v) {
                if (v != null) {
                  notifier.update((u) => u.copyWith(translationBackend: v));
                }
              },
              items: const [
                DropdownMenuItem(
                  value: TranslationBackend.nmtDefault,
                  child: Text('Built-in NMT (Gratis)'),
                ),
                DropdownMenuItem(
                  value: TranslationBackend.gemini,
                  child: Text('Gemini AI (BYOK)'),
                ),
                DropdownMenuItem(
                  value: TranslationBackend.openai,
                  child: Text('OpenAI (BYOK)'),
                ),
                DropdownMenuItem(
                  value: TranslationBackend.deepl,
                  child: Text('DeepL (BYOK)'),
                ),
              ],
            ),
          ),
          if (settings.translationBackend != TranslationBackend.nmtDefault)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: OutlinedButton.icon(
                onPressed: () =>
                    _showApiKeyDialog(context, ref, settings.translationBackend),
                icon: const Icon(Icons.key_rounded, size: 18),
                label: Text(
                  'Atur API Key ${settings.translationBackend.name.toUpperCase()}',
                ),
              ),
            ),

          const Divider(height: 28),
          Text('Unduhan & Penyimpanan Offline', style: theme.textTheme.titleLarge),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mode Offline Murni'),
            subtitle: const Text('Hanya tampilkan dan putar musik yang diunduh'),
            value: settings.offlineMode,
            onChanged: (v) =>
                notifier.update((u) => u.copyWith(offlineMode: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Unduh Otomatis Lagu Utama Offline'),
            subtitle: const Text(
              'Simpan otomatis 5 lagu pilihan Beranda agar langsung berputar tanpa menunggu loading',
            ),
            value: settings.autoPreloadHomeTracks,
            onChanged: (v) =>
                notifier.update((u) => u.copyWith(autoPreloadHomeTracks: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Unduh Hanya Melalui Wi-Fi'),
            value: settings.downloadOverWifiOnly,
            onChanged: (v) =>
                notifier.update((u) => u.copyWith(downloadOverWifiOnly: v)),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Kualitas Unduhan Offline'),
            trailing: DropdownButton<QualityProfile>(
              value: settings.downloadQuality,
              onChanged: (v) {
                if (v != null) {
                  notifier.update((u) => u.copyWith(downloadQuality: v));
                }
              },
              items: QualityProfile.values
                  .map((q) => DropdownMenuItem(
                        value: q,
                        child: Text(q.codecDescription),
                      ))
                  .toList(),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Unduhan Bersamaan', style: theme.textTheme.bodyLarge),
              Text('${settings.maxConcurrentDownloads} lagu'),
            ],
          ),
          Slider(
            value: settings.maxConcurrentDownloads.toDouble(),
            min: AppConstants.minConcurrentDownloads.toDouble(),
            max: AppConstants.maxConcurrentDownloads.toDouble(),
            divisions: 4,
            onChanged: (v) => notifier.update(
              (u) => u.copyWith(maxConcurrentDownloads: v.round()),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Batas Smart Cache', style: theme.textTheme.bodyLarge),
              Text(
                '${(settings.smartCacheLimitMb / 1024).toStringAsFixed(1)} GB',
              ),
            ],
          ),
          Slider(
            value: settings.smartCacheLimitMb.toDouble(),
            min: AppConstants.minCacheLimitMb.toDouble(),
            max: AppConstants.maxCacheLimitMb.toDouble(),
            divisions: 19,
            onChanged: (v) => notifier.update(
              (u) => u.copyWith(smartCacheLimitMb: v.round()),
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Bersihkan Smart Playback Cache'),
            subtitle: Text(
              'Terpakai ${TimeFormatter.formatBytes(storage.playbackCacheBytes)} · '
              'Unduhan eksplisit ${TimeFormatter.formatBytes(storage.offlineDownloadsBytes)}',
            ),
            trailing: TextButton(
              onPressed: () async {
                await dm.clearPlaybackCache();
                ref.invalidate(libraryDataProvider);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Smart cache dibersihkan')),
                  );
                }
              },
              child: const Text('Bersihkan'),
            ),
          ),

          if (PlatformCapabilities.isDesktop) ...[
            const Divider(height: 28),
            Text('Integrasi Desktop', style: theme.textTheme.titleLarge),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Minimize ke System Tray saat ditutup'),
              value: settings.minimizeToTray,
              onChanged: (v) =>
                  notifier.update((u) => u.copyWith(minimizeToTray: v)),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.picture_in_picture_alt_rounded),
              title: const Text('Mode Mini-Player Selalu di Atas'),
              subtitle: const Text('Jendela kaca ringkas 340x148'),
              onTap: () => ref
                  .read(desktopIntegrationProvider)
                  .toggleMiniPlayerWindow(),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _showApiKeyDialog(
    BuildContext context,
    WidgetRef ref,
    TranslationBackend backend,
  ) async {
    final store = ref.read(credentialStoreProvider);
    final existing = await store.loadApiKey(backend.name);
    final ctrl = TextEditingController(text: existing ?? '');
    if (!context.mounted) return;
    final key = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('API Key ${backend.name.toUpperCase()}'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'API Key (disimpan terenkripsi)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (key != null) {
      await store.saveApiKey(backend.name, key);
    }
  }
}

class _EmailProgressCard extends ConsumerStatefulWidget {
  const _EmailProgressCard();

  @override
  ConsumerState<_EmailProgressCard> createState() => _EmailProgressCardState();
}

class _EmailProgressCardState extends ConsumerState<_EmailProgressCard> {
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  String? _localValidation;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitLink() async {
    final email = _emailCtrl.text.trim();
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _localValidation = 'Masukkan alamat email yang valid.');
      return;
    }
    setState(() => _localValidation = null);

    final svc = ref.read(progressSyncServiceProvider);
    final res = await svc.linkAndSyncEmail(
      email,
      displayName: _nameCtrl.text.trim(),
      restoreIfFound: true,
      overwriteActiveTrack: true,
    );

    if (res.restored) {
      await ref.read(settingsProvider.notifier).reloadFromDb();
      await ref.read(libraryDataProvider.notifier).refresh();
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.message),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(progressSyncProvider);
    final svc = ref.read(progressSyncServiceProvider);
    final theme = Theme.of(context);

    return LiquidGlassSurface(
      borderRadius: 22,
      blurSigma: 22,
      isElevated: false,
      padding: const EdgeInsets.all(16),
      child: sync.isLinked
          ? _buildLinkedView(context, theme, sync, svc)
          : _buildLinkForm(context, theme, sync),
    );
  }

  Widget _buildLinkForm(
    BuildContext context,
    ThemeData theme,
    ProgressSyncState sync,
  ) {
    final error = _localValidation ?? sync.errorMessage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.14),
              child: Icon(
                Icons.mark_email_read_outlined,
                color: theme.colorScheme.primary,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Simpan Progress dengan Email',
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(
                    'Simpan posisi lagu, antrean, lagu disukai, playlist, dan offset lirik.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _emailCtrl,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submitLink(),
          decoration: const InputDecoration(
            labelText: 'Alamat Email',
            hintText: 'contoh@email.com',
            prefixIcon: Icon(Icons.email_outlined),
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _nameCtrl,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: 'Nama Tampilan (opsional)',
            prefixIcon: Icon(Icons.badge_outlined),
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: 8),
          Text(
            error,
            style: TextStyle(fontSize: 12, color: theme.colorScheme.error),
          ),
        ],
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: sync.isSyncing ? null : _submitLink,
            icon: sync.isSyncing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.cloud_upload_outlined, size: 18),
            label: Text(
              sync.isSyncing
                  ? 'Menyinkronkan...'
                  : 'Tautkan Email & Simpan Progress',
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLinkedView(
    BuildContext context,
    ThemeData theme,
    ProgressSyncState sync,
    ProgressSyncService svc,
  ) {
    final lastTime = sync.lastSyncedAt != null
        ? TimeOfDay.fromDateTime(
            DateTime.fromMillisecondsSinceEpoch(sync.lastSyncedAt!),
          ).format(context)
        : 'aktif';
    final posText = TimeFormatter.formatDuration(
      Duration(milliseconds: sync.lastPositionMs),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.16),
              child: Icon(
                Icons.cloud_done_rounded,
                color: theme.colorScheme.primary,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sync.displayName?.isNotEmpty == true
                        ? sync.displayName!
                        : (sync.linkedEmail ?? 'Email Tertaut'),
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(
                    '${sync.linkedEmail} · Tersimpan ($lastTime)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          sync.lastTrackTitle != null
              ? 'Terakhir diputar: ${sync.lastTrackTitle} ($posText) · '
                  '${sync.likedCount} disukai · ${sync.playlistCount} playlist'
              : '${sync.likedCount} disukai · ${sync.playlistCount} playlist tersimpan otomatis',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: sync.isSyncing
                  ? null
                  : () async {
                      final ok = await svc.saveCurrentProgress();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              ok
                                  ? 'Progress disimpan ke ${sync.linkedEmail}'
                                  : 'Progress tersimpan secara lokal',
                            ),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      }
                    },
              icon: const Icon(Icons.sync_rounded, size: 17),
              label: const Text('Simpan Sekarang'),
            ),
            OutlinedButton.icon(
              onPressed: sync.isSyncing
                  ? null
                  : () async {
                      final res = await svc.linkAndSyncEmail(
                        sync.linkedEmail!,
                        restoreIfFound: true,
                        overwriteActiveTrack: true,
                      );
                      await ref.read(settingsProvider.notifier).reloadFromDb();
                      await ref.read(libraryDataProvider.notifier).refresh();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(res.message),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      }
                    },
              icon: const Icon(Icons.restore_rounded, size: 17),
              label: const Text('Muat Progress'),
            ),
            TextButton(
              onPressed: () => svc.unlinkEmail(),
              child: const Text('Putuskan Email'),
            ),
          ],
        ),
      ],
    );
  }
}
