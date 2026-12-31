import 'package:flutter/material.dart';

import '../models/island.dart';
import '../theme/app_theme.dart';
import '../theme/design_roles.dart';

class ImportedThemePreview extends StatelessWidget {
  const ImportedThemePreview(this.file, {super.key});
  final DesignFile file;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final mode in [Brightness.light, Brightness.dark]) _sample(mode),
    ],
  );

  Widget _sample(Brightness mode) {
    final light = mode == Brightness.light;
    final theme = AppTheme.imported(
      light ? file.light! : file.dark!,
      mode,
      roles: file.roles(mode),
    );
    final r = theme.extension<DesignRoles>()!;
    final scheme = theme.colorScheme;
    return Theme(
      data: theme,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: r.bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: r.line),
        ),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  light ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                  color: r.accent,
                  size: 19,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    light ? 'Light' : 'Dark',
                    style: theme.textTheme.titleMedium?.copyWith(color: r.text),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: r.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(Icons.add, color: r.onPrimary, size: 18),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                color: r.surface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Rs. 2,450',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: r.data,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        Text(
                          '+3,000',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: r.green,
                          ),
                        ),
                        Text(
                          '−550',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.error,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
