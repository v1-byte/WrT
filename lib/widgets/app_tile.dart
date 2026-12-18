import 'package:flutter/material.dart';
import '../models/app_info.dart';

class AppTile extends StatelessWidget {
  final AppInfoModel app;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool isFavorite;

  const AppTile({
    super.key,
    required this.app,
    required this.onTap,
    this.onLongPress,
    this.isFavorite = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (app.icon != null && app.icon!.isNotEmpty)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        app.icon!,
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _fallbackAvatar(theme),
                       filterQuality: FilterQuality.high,
),
                    )
                  else
                    _fallbackAvatar(theme),
                  const SizedBox(height: 8),
                  Text(
                    app.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            if (isFavorite)
              const Positioned(
                top: 6,
                right: 6,
                child: Icon(Icons.star, size: 14, color: Colors.amber),
              ),
          ],
        ),
      ),
    );
  }

  Widget _fallbackAvatar(ThemeData theme) {
    return CircleAvatar(
      radius: 22,
      backgroundColor: theme.colorScheme.primaryContainer,
      child: Text(
        app.name.isNotEmpty ? app.name[0].toUpperCase() : '?',
        style: TextStyle(
          color: theme.colorScheme.onPrimaryContainer,
          fontWeight: FontWeight.bold,
          fontSize: 18,
        ),
      ),
    );
  }
}
