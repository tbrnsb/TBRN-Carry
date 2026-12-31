import 'package:flutter/material.dart';

import '../theme/design_roles.dart';
import '../theme/app_tokens.dart';

class TabAddButton extends StatelessWidget {
  const TabAddButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });
  final IconData? icon;

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final tokens = AppTokens.of(context);

    return FloatingActionButton.extended(
      onPressed: onPressed,
      backgroundColor: roles.primary,
      foregroundColor: roles.onPrimary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(
          tokens.isDot ? tokens.controlRadius : 18,
        ),
      ),
      icon: icon == null
          ? Icon(Icons.add_rounded, size: 22, color: roles.onPrimary)
          : AddMark(icon!),
      label: Text(
        label,
        maxLines: 1,
        style: TextStyle(
          fontFamily: tokens.displayFamily,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          fontVariations: const [FontVariation('wght', 600)],
          color: roles.onPrimary,
        ),
      ),
    );
  }
}

class AddMark extends StatelessWidget {
  const AddMark(this.icon, {super.key});
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final fg =
        IconTheme.of(context).color ?? Theme.of(context).colorScheme.onPrimary;
    final bg =
        Material.of(context).color ?? Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 30,
        child: Stack(
          children: [
            Positioned(left: 0, top: 1, child: Icon(icon, size: 25, color: fg)),
            Positioned(
              right: 0,
              bottom: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: fg,
                  shape: BoxShape.circle,
                  border: Border.all(color: bg, width: 1.6),
                ),
                child: Icon(Icons.add_rounded, size: 14, color: bg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
