import 'package:material_ui/material_ui.dart';

import '../../core/constants/design_tokens.dart';
import 'liquid_glass_surface.dart';
import 'spring_pressable.dart';

/// Purposeful Loading, Empty, and Error states (R-27) + Offline Status Banner (PRD 6.4).
class AetheriaLoadingState extends StatelessWidget {
  final String message;

  const AetheriaLoadingState({
    super.key,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 32,
              height: 32,
              child: CircularProgressIndicator(strokeWidth: 2.6),
            ),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

class AetheriaEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final String? actionLabel;
  final VoidCallback? onAction;

  const AetheriaEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 44,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                description,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 18),
                SpringPressable(
                  semanticLabel: actionLabel,
                  onPressed: onAction,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      color: isDark
                          ? Colors.white
                          : DesignTokens.lightTextPrimary,
                    ),
                    child: Text(
                      actionLabel!,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? DesignTokens.lightTextPrimary
                            : Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class AetheriaErrorState extends StatelessWidget {
  final String title;
  final String detail;
  final String actionLabel;
  final VoidCallback onRetry;

  const AetheriaErrorState({
    super.key,
    required this.title,
    required this.detail,
    this.actionLabel = 'Coba Lagi',
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off_rounded,
                size: 42,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                detail,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 18),
              SpringPressable(
                semanticLabel: actionLabel,
                onPressed: onRetry,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    color: isDark
                        ? Colors.white
                        : DesignTokens.lightTextPrimary,
                  ),
                  child: Text(
                    actionLabel,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? DesignTokens.lightTextPrimary
                          : Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Top glass banner shown automatically in True Offline Mode (PRD 6.4).
class OfflineModeBanner extends StatelessWidget {
  final VoidCallback? onOpenDownloads;

  const OfflineModeBanner({super.key, this.onOpenDownloads});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: LiquidGlassSurface(
        borderRadius: 18,
        blurSigma: 18,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        isElevated: false,
        child: Row(
          children: [
            Icon(
              Icons.wifi_off_rounded,
              size: 18,
              color: theme.colorScheme.onSurface,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Offline Mode: Menampilkan musik yang diunduh',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            if (onOpenDownloads != null)
              SpringPressable(
                semanticLabel: 'Lihat unduhan offline',
                onPressed: onOpenDownloads,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Text(
                    'Unduhan',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
