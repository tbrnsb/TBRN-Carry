part of 'category_management_screen.dart';

typedef _Leaf = ({Color color, IconData icon, String text, double share});

/// Draw from the spine out. The widest strip stays behind the others.
class _Fan extends StatelessWidget {
  const _Fan(this.leaves, {this.onTap});
  final List<_Leaf> leaves;
  final ValueChanged<int>? onTap;
  @override
  Widget build(BuildContext context) {
    final size = leaves.length;
    return SizedBox(
      height: 202,
      width: 194,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final (i, leaf) in leaves.indexed)
            Positioned(
              left: 1,
              bottom: 4,
              child: Transform.rotate(
                angle: size == 1 ? 0 : -1.37 * (1 - i / (size - 1)),
                alignment: const Alignment(-.78, 0),
                child: Material(
                  elevation: 2,
                  shadowColor: Colors.black38,
                  color: leaf.color,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: onTap == null ? null : () => onTap!(i),
                    child: Container(
                      width: 132 + 56 * leaf.share,
                      height: 49,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      child: Builder(
                        builder: (ctx) {
                          final ink = leaf.color.computeLuminance() > .21
                              ? const Color(0xff082224)
                              : Colors.white;
                          return Row(
                            children: [
                              Icon(Icons.adjust_rounded, color: ink, size: 15),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  leaf.text,
                                  textAlign: TextAlign.right,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: ink,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(leaf.icon, size: 18, color: ink),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MonthFan extends StatelessWidget {
  const _MonthFan(
    this.items,
    this.activity,
    this.unit,
    this.page,
    this.pages,
    this.turn,
    this.open,
  );
  final List<CustomCategory> items;
  final Map<String, _CategoryActivity> activity;
  final Currency unit;
  final int page, pages;
  final ValueChanged<int> turn, open;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final slice = items.skip(page * 8).take(8).toList();
    int amount(CustomCategory c) => activity[c.id]?.totals[unit] ?? 0;
    final total = items.fold<int>(0, (t, c) => t + amount(c));
    final peak = amount(items.first);
    final count = items.fold<int>(
      0,
      (t, c) => t + (activity[c.id]?.count ?? 0),
    );
    final crowded = slice.length > 5;
    Widget blade(int i) {
      final c = slice[i];
      final ratio = peak == 0 ? 0.0 : amount(c) / peak;
      final pct = total == 0 ? 0 : 100 * amount(c) / total;
      final percent = pct > 0 && pct < 1 ? '<1%' : '${pct.round()}%';
      final paper = Color.lerp(c.resolvedColor, const Color(0xffffefd3), .17)!;
      final ink = paper.computeLuminance() > .18
          ? const Color(0xff071919)
          : Colors.white;
      final angle =
          -(slice.length - i - 1) * (1.42 / (slice.length - 1).clamp(3, 7));
      return Positioned(
        left: 10,
        bottom: 10,
        child: TweenAnimationBuilder<double>(
          key: ValueKey(c.id),
          tween: Tween(begin: 0.0, end: angle),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          builder: (_, value, child) => Transform.rotate(
            angle: value,
            alignment: Alignment.centerLeft,
            origin: const Offset(34, 0),
            child: child,
          ),
          child: Material(
            color: paper,
            elevation: 3,
            shadowColor: Colors.black38,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => open(i),
              child: Semantics(
                button: true,
                label: '${c.name}, $percent',
                excludeSemantics: true,
                child: Container(
                  decoration: amount(c) == 0
                      ? const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Color(0x19ffffff),
                              Color(0x19ffffff),
                              Color(0x05000000),
                              Color(0x05000000),
                            ],
                            stops: [0, .5, .5, 1],
                            begin: Alignment.centerLeft,
                            end: Alignment(-.9, 0),
                            tileMode: TileMode.repeated,
                          ),
                        )
                      : null,
                  width: 193 + 79 * ratio,
                  height: crowded ? 53 : 67,
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: 11,
                      bottom: crowded && i < slice.length - 1 ? 24 : 0,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          percent,
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: ink,
                            fontSize: crowded ? 14 : 17,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(c.icon, size: crowded ? 18 : 22, color: ink),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final height = slice.length == 1
        ? 90.0
        : slice.length == 2
        ? 202.0
        : 300.0;
    final amountText = AppFormat.money(
      unit.fromMinorUnits(total),
      symbol: unit.symbol,
    );
    final pager = Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Previous fan',
            onPressed: () => turn(page - 1),
            icon: const Icon(Icons.chevron_left),
          ),
          Text('${page + 1} / $pages', style: theme.textTheme.labelMedium),
          IconButton(
            tooltip: 'Next fan',
            onPressed: () => turn(page + 1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth.clamp(0.0, 400.0);
        final small =
            (slice.length > 3 && amount(slice[2]) > peak * .78) ||
            w < 330 ||
            MediaQuery.textScalerOf(context).scale(14) > 17;
        final separatePager = small || amount(slice.last) > peak * .35;
        final fan = GestureDetector(
          onHorizontalDragEnd: pages == 1
              ? null
              : (d) {
                  if ((d.primaryVelocity ?? 0).abs() > 100) {
                    turn(page + (d.primaryVelocity! < 0 ? 1 : -1));
                  }
                },
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 210),
            child: SizedBox(
              key: ValueKey(slice.first.id),
              width: w,
              height: height * w / 360,
              child: FittedBox(
                child: SizedBox(
                  width: 360,
                  height: height,
                  child: Stack(
                    children: [
                      for (int i = 0; i < slice.length; i++) blade(i),
                      Positioned(
                        left: 34,
                        bottom: crowded ? 26.5 : 33.5,
                        child: const IgnorePointer(
                          child: CircleAvatar(
                            radius: 10,
                            backgroundColor: Color(0xff143430),
                            child: CircleAvatar(
                              radius: 5,
                              backgroundColor: Color(0xffffefd3),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        final summary = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              CivilCalendar.display.range(DateTime.now()),
              style: AppType.meta(scheme),
            ),
            Text(
              amountText,
              textAlign: TextAlign.right,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              count == 1 ? '1 entry' : '$count entries',
              style: AppType.meta(scheme),
            ),
          ],
        );
        return Column(
          children: [
            if (small || slice.length <= 2)
              Align(alignment: Alignment.centerRight, child: summary),
            Center(
              child: SizedBox(
                width: w,
                child: Stack(
                  children: [
                    fan,
                    if (!small && slice.length > 2)
                      Positioned(
                        top: 0,
                        right: 0,
                        width: w * .45,
                        child: IgnorePointer(
                          child: FittedBox(
                            alignment: Alignment.centerRight,
                            fit: BoxFit.scaleDown,
                            child: summary,
                          ),
                        ),
                      ),
                    if (!separatePager && pages > 1)
                      Positioned(
                        right: 0,
                        bottom: 8,
                        width: w * .35,
                        child: FittedBox(fit: BoxFit.scaleDown, child: pager),
                      ),
                  ],
                ),
              ),
            ),
            if (separatePager && pages > 1)
              Align(alignment: Alignment.centerRight, child: pager),
            const SizedBox(height: 12),
          ],
        );
      },
    );
  }
}

String? _suggestIcon(String name) {
  final value = name.trim().toLowerCase();
  if (value.length < 3) return null;
  const suggestions = {
    'camera': ['photo', 'camera', 'lens'],
    'cafe': ['cafe', 'coffee', 'tea', 'latte'],
    'restaurant': ['food', 'meal', 'lunch', 'dinner'],
    'fitness': ['gym', 'workout', 'fitness'],
    'bus': ['bus', 'fare', 'commute'],
    'flight': ['flight', 'airline'],
    'home': ['home', 'rent', 'house'],
    'medicine': ['medicine', 'pharmacy'],
    'book': ['book', 'study'],
    'music': ['music', 'concert'],
    'wallet': ['wallet', 'cash'],
    'laptop': ['laptop', 'tech', 'computer'],
    'repair': ['repair', 'maintenance'],
    'shop': ['shop', 'grocer'],
    'pizza': ['pizza'],
    'heart': ['gift', 'present'],
    'car': ['car', 'taxi', 'fuel'],
    'movie': ['movie', 'film'],
  };
  for (final e in suggestions.entries) {
    if (e.value.any((s) => s.startsWith(value) || value.contains(s))) {
      return e.key;
    }
  }
  return null;
}
