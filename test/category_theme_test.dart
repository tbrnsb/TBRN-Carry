import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

/// EVERY built-in category has to look right in EVERY palette.
///
/// The registry hexes are TUNED FOR ONE PALETTE. They were fixed against the
/// original cream page, which is why `AppCategoryColour` exists — it re-derives them per
/// surface so they clear 3:1 wherever they land. It was written, tested, and
/// then used in one place out of twenty-nine, so on Gruvbox, Catppuccin and
/// Solitude the raw hex was drawn everywhere anyway: category chips, donut
/// slices, detail headers, budgets, search results. That is what "does not match
/// the theme" means in practice, and no amount of resolver is invisible while
/// nothing calls it.
///
/// This group is the guard: it walks all six specs, and every built-in must come
/// back readable on all three surfaces.
void main() {
  group('every built-in category is themed', () {
    const minimumContrast = 3.0;

    /// The two sets a breakdown can draw together.
    ///
    /// A donut is EITHER spending OR income, and the suggested "Other" types join
    /// the expense side, so that is the partition that has to hold up: resolving
    /// each side alone is what stops a fix on one palette moving a colour onto its
    /// neighbour in the other.
    List<CategoryMeta> expenseSide() => [
      ...CategoryRegistry.expenseCategories(),
      ...CategoryRegistry.suggestedExpenseTypes(),
    ];

    List<CategoryMeta> incomeSide() => CategoryRegistry.incomeCategories();

    for (final spec in [
      AppPalettes.dotLight,
      AppPalettes.dotDark,
      AppPalettes.catppuccinLatte,
      AppPalettes.catppuccinMocha,
      AppPalettes.solitudeDark,
      AppPalettes.gruvboxDark,
    ]) {
      test(
        'every category clears 3:1 on all three ${spec.palette.name} surfaces',
        () {
          final tooLow = <String>[];
          for (final surface in {
            'page': spec.background,
            'raised': spec.surfaceLow,
            'flat': spec.surfaceHigh,
          }.entries) {
            final resolved = AppCategoryColour.allBuiltInOn(surface.value);
            for (final meta in [...expenseSide(), ...incomeSide()]) {
              final colour = resolved[meta.name];
              if (colour == null) {
                tooLow.add('${meta.name} has no themed colour at all');
                continue;
              }
              final ratio = _contrastRatio(colour, surface.value);
              if (ratio < minimumContrast) {
                tooLow.add(
                  '${meta.name} ${ratio.toStringAsFixed(2)} on ${surface.key}',
                );
              }
            }
          }
          expect(tooLow, isEmpty, reason: tooLow.join('; '));
        },
      );
    }

    test(
      'the themed colour actually DIFFERS from the raw hex on some palette',
      () {
        // The guard above would pass on a resolver that returned the registry
        // colour unchanged, because the hexes were tuned for the original light
        // palette. So assert the resolver MOVES something somewhere — otherwise
        // this whole file could be satisfied by a function that ignores its
        // argument.
        final gruvbox = AppPalettes.gruvboxDark.surfaceHigh;
        final resolved = AppCategoryColour.allBuiltInOn(gruvbox);
        final moved = [
          ...expenseSide(),
          ...incomeSide(),
        ].where((m) => resolved[m.name] != m.color).length;

        expect(
          moved,
          greaterThan(0),
          reason:
              'on a palette the hexes were not tuned for, something has to '
              'change; nothing changing means the resolver is not being used',
        );
      },
    );

    test('theming keeps the categories tellable apart', () {
      // The whole point of moving the SET rather than one colour at a time. If
      // this drops below the threshold the fix has started merging two slices
      // into one, which is worse than the low contrast it was solving.
      for (final spec in [
        AppPalettes.gruvboxDark,
        AppPalettes.catppuccinMocha,
        AppPalettes.solitudeDark,
      ]) {
        for (final surface in [spec.background, spec.surfaceHigh]) {
          final resolved = AppCategoryColour.allBuiltInOn(surface);
          final tooClose = <String>[];
          // ALL of them, not just the expense side. The first version of this
          // test checked expense-side only and passed while `gear` and
          // `freelance` sat 59 apart -- one is an expense category and one is an
          // income category, and both are drawn as chips, swatches and detail
          // headers on the same screens, so they have to be told apart just as
          // much as two that share a donut.
          final side = [...expenseSide(), ...incomeSide()];
          for (var i = 0; i < side.length; i++) {
            for (var j = i + 1; j < side.length; j++) {
              final distance = _colourDistance(
                resolved[side[i].name]!,
                resolved[side[j].name]!,
              );
              if (distance < 150) {
                tooClose.add(
                  '${side[i].name}/${side[j].name} ${distance.toStringAsFixed(0)}',
                );
              }
            }
          }
          expect(
            tooClose,
            isEmpty,
            reason: 'on ${spec.palette.name}: ${tooClose.join('; ')}',
          );
        }
      }
    });

    test('theming never washes a category out to grey', () {
      // Clearing contrast by desaturating is the easy way and the wrong one: a
      // donut of grey slices is worse than one of dim slices.
      for (final spec in [
        AppPalettes.solitudeLight,
        AppPalettes.gruvboxDark,
        AppPalettes.catppuccinLatte,
        AppPalettes.solitudeDark,
      ]) {
        final resolved = AppCategoryColour.allBuiltInOn(spec.background);
        final grey = [...expenseSide(), ...incomeSide()]
            .where(
              (m) => HSVColor.fromColor(resolved[m.name]!).saturation <= 0.05,
            )
            .map((m) => m.name);

        expect(
          grey,
          isEmpty,
          reason:
              'on ${spec.palette.name}, these went grey: ${grey.join(', ')}',
        );
      }
    });

    test('a user-chosen custom colour is left exactly as it was picked', () {
      // The one colour in the app the app has no business restyling.
      const picked = Color(0xFF7C3AED);
      final meta = CategoryRegistry.metaForCustom(
        const CustomCategory(
          name: 'Hobby',
          kind: CategoryKind.expense,
          colorValue: 0xFF7C3AED,
        ),
      );
      expect(meta.color, picked);

      for (final spec in [
        AppPalettes.solitudeLight,
        AppPalettes.gruvboxDark,
        AppPalettes.solitudeDark,
      ]) {
        for (final surface in [spec.background, spec.surfaceHigh]) {
          expect(
            AppCategoryColour.forMeta(meta, surface),
            picked,
            reason:
                'a custom category must not be re-derived per theme; it was '
                'chosen on purpose',
          );
        }
      }
    });

    test('forMeta agrees with allBuiltInOn', () {
      // Two entry points that disagree would be worse than either being absent,
      // because a caller could pick the wrong one and see a different colour from
      // its neighbour on the same screen.
      const surfaces = [
        AppPalettes.gruvboxDark,
        AppPalettes.catppuccinMocha,
        AppPalettes.solitudeLight,
      ];
      for (final spec in surfaces) {
        for (final surface in [spec.background, spec.surfaceHigh]) {
          final batch = AppCategoryColour.allBuiltInOn(surface);
          for (final meta in [...expenseSide(), ...incomeSide()]) {
            expect(
              AppCategoryColour.forMeta(meta, surface),
              batch[meta.name],
              reason: '${meta.name} differs between the single and batch paths',
            );
          }
        }
      }
    });
  });
  group('the colour picker withholds what is already in use', () {
    // A category is identified by its colour on a chart, in a legend and in a
    // list. Two categories sharing one are two things a person cannot tell
    // apart, and the picker used to offer every swatch regardless.
    test('no swatch collides with a built-in EXPENSE category', () {
      final available = CategoryColours.availableFor(
        kind: CategoryKind.expense,
      );
      final builtin = CategoryRegistry.expenseCategories()
          .map((m) => m.color.toARGB32())
          .toSet();

      for (final swatch in available) {
        expect(
          builtin,
          isNot(contains(swatch)),
          reason: 'a custom expense must not be offered a built-in colour',
        );
      }
    });

    test('no swatch collides with a built-in INCOME category', () {
      final available = CategoryColours.availableFor(kind: CategoryKind.income);
      final builtin = CategoryRegistry.incomeCategories()
          .map((m) => m.color.toARGB32())
          .toSet();

      for (final swatch in available) {
        expect(builtin, isNot(contains(swatch)));
      }
    });

    test('the expanded palette reaches both sides of the ledger', () {
      // The new colours are not decoration: each one has to be offered on the
      // side its family belongs to, or half of them are dead swatches.
      final expense = CategoryColours.availableFor(kind: CategoryKind.expense);
      final income = CategoryColours.availableFor(kind: CategoryKind.income);

      expect(expense, containsAll(<int>[0xFFC99A3E, 0xFFC56B52, 0xFF8A4B62]));
      expect(income, containsAll(<int>[0xFF6FA394, 0xFF4E6E8E, 0xFF8E7CC3]));

      expect(
        expense.toSet().intersection(income.toSet()),
        isEmpty,
        reason: 'the warm and cool grids must stay disjoint',
      );
    });

    test('the two kinds are offered different colours', () {
      // THE FAULT. The offered colours were the 24 swatches alone, and the
      // built-in category colours have ZERO intersection with that list, so
      // `used` was assembled out of a set the pool could never contain, the
      // filter removed nothing, and Income and Expense drew pixel-identical
      // grids while the Kind control above them changed. The rule the function
      // documents — same colour on the other side of the ledger is fine, on
      // this side it is a collision — was unreachable.
      final expense = CategoryColours.availableFor(kind: CategoryKind.expense);
      final income = CategoryColours.availableFor(kind: CategoryKind.income);

      // The grids may happen to have equal counts (sand balances them today),
      // so "different lengths" is not the claim. Each grid must contain a
      // colour the other does not, which a single shared pool could not do.
      expect(
        income,
        contains(0xFF7DAEA3), // teal — cool side
        reason: 'the income grid must have its own colours',
      );
      expect(
        expense,
        contains(0xFFD8A657), // amber — warm side
        reason: 'the expense grid must have its own colours',
      );
      expect(income, isNot(contains(0xFFD8A657)));
      expect(expense, isNot(contains(0xFF7DAEA3)));
      // The stronger claim the family rule makes: the two grids are disjoint,
      // not merely different. A colour offered on the income side is never
      // offered on the expense side, and vice versa.
      expect(
        expense.toSet().intersection(income.toSet()),
        isEmpty,
        reason: 'the cool income grid and the warm expense grid must not share',
      );
    });

    test('a built-in colour is withheld from its own kind', () {
      // The claim, stated so it cannot pass vacuously. The old tests only ever
      // asserted that an offered colour was NOT a built-in one, which a pool
      // that simply never contained any built-in colour passes for free.
      for (final meta in CategoryRegistry.expenseCategories()) {
        final value = meta.color.toARGB32();
        expect(
          CategoryColours.availableFor(kind: CategoryKind.expense),
          isNot(contains(value)),
          reason: '"${meta.name}" already uses this on the expense side',
        );
      }

      for (final meta in CategoryRegistry.incomeCategories()) {
        final value = meta.color.toARGB32();
        expect(
          CategoryColours.availableFor(kind: CategoryKind.income),
          isNot(contains(value)),
          reason: '"${meta.name}" already uses this on the income side',
        );
      }
    });

    test('the family rule, not the kind alone, decides a cross-kind offer', () {
      // Cross-kind sharing is still allowed — they are never in the same chart
      // — but the two pickers themselves are now warm and cool. So a built-in
      // hue of the opposite kind is offered only when it belongs to this
      // kind's family.
      for (final meta in CategoryRegistry.incomeCategories()) {
        final value = meta.color.toARGB32();
        final offered = CategoryColours.availableFor(
          kind: CategoryKind.expense,
        );
        expect(
          offered,
          CategoryColours.isWarm(value)
              ? contains(value)
              : isNot(contains(value)),
          reason:
              '"${meta.name}" is ${CategoryColours.isWarm(value) ? 'warm' : 'cool'}, '
              'so the expense picker must ${CategoryColours.isWarm(value) ? 'offer' : 'withhold'} it',
        );
      }

      for (final meta in CategoryRegistry.expenseCategories()) {
        final value = meta.color.toARGB32();
        final offered = CategoryColours.availableFor(kind: CategoryKind.income);
        // Sand is the documented exception. The owner's cool set is teal, blue,
        // green, violet and sand, so income offers it even though the wheel
        // calls its hue warm. Every other expense hue follows the rule.
        if (value == CategoryColours.sand) {
          expect(
            offered,
            contains(value),
            reason:
                '"${meta.name}" is the palette\'s sand and belongs to the '
                'income set by name, not by hue',
          );
          continue;
        }
        expect(
          offered,
          CategoryColours.isWarm(value)
              ? isNot(contains(value))
              : contains(value),
          reason:
              '"${meta.name}" is ${CategoryColours.isWarm(value) ? 'warm' : 'cool'}, '
              'so the income picker must ${CategoryColours.isWarm(value) ? 'withhold' : 'offer'} it',
        );
      }
    });

    test('the income grid offers the owner\'s cool set, sand included', () {
      final income = CategoryColours.availableFor(kind: CategoryKind.income);

      // D10, stated as names and as values so a recolour cannot pass quietly.
      expect(
        income,
        containsAll(<int>[
          0xFF7DAEA3, // teal
          0xFF6C9BC7, // blue
          0xFF89B482, // green
          0xFF7A5C8E, // violet
          CategoryColours.sand, // sand
        ]),
      );
      expect(CategoryColours.nameOf(CategoryColours.sand), 'sand');

      // The exception is by palette in BOTH directions: expense has always
      // taken sand (its hue is warm) and must keep taking it.
      expect(
        CategoryColours.belongsTo(CategoryColours.sand, CategoryKind.income),
        isTrue,
      );
      expect(
        CategoryColours.belongsTo(CategoryColours.sand, CategoryKind.expense),
        isTrue,
      );
      expect(CategoryColours.isWarm(CategoryColours.sand), isTrue);
    });

    test('the income picker offers cool colours plus the sand exception', () {
      final available = CategoryColours.availableFor(kind: CategoryKind.income);
      expect(available, isNotEmpty);

      // Exactly ONE warm value may appear on the income grid, and it is sand.
      // Stated as a list rather than a skip, so a second hue crossing the line
      // would fail here instead of passing unnoticed.
      expect(
        available.where((value) => !CategoryColours.isCool(value)),
        [CategoryColours.sand],
        reason:
            'sand is the palette\'s one deliberate cool-side exception; no '
            'other warm hue may be offered to an income category',
      );

      for (final value in available) {
        if (value == CategoryColours.sand) continue;
        expect(
          CategoryColours.isCool(value),
          isTrue,
          reason:
              '#${value.toRadixString(16)} is warm and must not be offered to '
              'an income category',
        );
        expect(
          HSLColor.fromColor(Color(value)).hue,
          allOf(greaterThan(50), lessThan(330)),
        );
      }
    });

    test('the sand exception costs expense no warm colour', () {
      final expense = CategoryColours.availableFor(kind: CategoryKind.expense);
      expect(expense, isNotEmpty);

      // The warm swatches the expense grid already offered stay on offer.
      expect(expense, contains(0xFFB0A090)); // stone
      expect(expense, contains(0xFF9C8B7A)); // taupe
      expect(expense, contains(0xFFD8A657)); // amber
      for (final value in expense) {
        expect(
          CategoryColours.isWarm(value),
          isTrue,
          reason:
              '#${value.toRadixString(16)} is cool and must not be offered to '
              'an expense category',
        );
      }

      // Sand itself is still withheld from expense only because Other already
      // wears it — unchanged. The exception added an income offer, not an
      // expense one, and the two grids stay disjoint.
      expect(expense, isNot(contains(CategoryColours.sand)));
      expect(
        expense.toSet().intersection(
          CategoryColours.availableFor(kind: CategoryKind.income).toSet(),
        ),
        isEmpty,
      );
    });

    test(
      'defaultFor(income) falls back to sand when it is all that is left',
      () {
        // Consume every other colour the income grid can offer. Sand is a
        // palette exception, not a first choice: it must be the fallback only
        // once the cool pool is exhausted.
        final pool = CategoryColours.availableFor(kind: CategoryKind.income)
            .where((value) => value != CategoryColours.sand)
            .toList();
        final existing = [
          for (var i = 0; i < pool.length; i++)
            CustomCategory(
              name: 'Filler $i',
              kind: CategoryKind.income,
              colorValue: pool[i],
            ),
        ];

        expect(
          CategoryColours.availableFor(
            kind: CategoryKind.income,
            existing: existing,
          ),
          [CategoryColours.sand],
        );
        expect(
          CategoryColours.defaultFor(
            kind: CategoryKind.income,
            existing: existing,
          ),
          CategoryColours.sand,
        );
      },
    );

    test('the expense picker offers only warm colours', () {
      final available = CategoryColours.availableFor(
        kind: CategoryKind.expense,
      );
      expect(available, isNotEmpty);
      for (final value in available) {
        expect(
          CategoryColours.isWarm(value),
          isTrue,
          reason:
              '#${value.toRadixString(16)} is cool and must not be offered to '
              'an expense category',
        );
      }
    });

    test('a new category defaults into its own family', () {
      final income = CategoryColours.defaultFor(kind: CategoryKind.income);
      final expense = CategoryColours.defaultFor(kind: CategoryKind.expense);

      expect(CategoryColours.isCool(income), isTrue);
      expect(CategoryColours.isWarm(expense), isTrue);
      // Specifically NOT the generic warm taupe that used to be the custom
      // default for every new category.
      expect(income, isNot(0xFF9C8B7A));
    });

    test('an existing colour outside the family is kept, not recoloured', () {
      // A record written before the family rule existed is edited, not
      // migrated: its own colour stays on offer and the record is untouched.
      const warmIncome = CustomCategory(
        name: 'Legacy income',
        kind: CategoryKind.income,
        colorValue: 0xFFDE741D,
      );
      final available = CategoryColours.availableFor(
        kind: CategoryKind.income,
        existing: const [warmIncome],
        keepColour: warmIncome.colorValue,
      );

      expect(available, contains(warmIncome.colorValue!));
      expect(warmIncome.colorValue, 0xFFDE741D);
      expect(warmIncome.resolvedColor, const Color(0xFFDE741D));
    });

    test('a custom colour colliding with a built-in is what gets withheld', () {
      // The half the swatch-only pool could not exercise: a category that
      // already holds a built-in colour of its own kind must not be able to
      // hand that colour to another one.
      final taken = CategoryRegistry.expenseCategories().first.color.toARGB32();
      final available = CategoryColours.availableFor(
        kind: CategoryKind.expense,
        existing: [
          CustomCategory(name: 'Coffee', colorValue: taken),
          CustomCategory(name: 'Tea'),
        ],
      );

      expect(available, isNot(contains(taken)));
    });

    test('a colour already used by a custom category is withheld', () {
      final taken = CategoryColours.swatches.first;
      final available = CategoryColours.availableFor(
        kind: CategoryKind.expense,
        existing: [CustomCategory(name: 'Coffee', colorValue: taken)],
      );

      expect(available, isNot(contains(taken)));
    });

    test('editing a category keeps a BUILT-IN colour available', () {
      // The same courtesy for a colour that is now in the pool. A category
      // that already holds one — written by a build that offered the built-ins,
      // or handed one on import — must not open as nothing-selected and then
      // save as something the user never chose.
      final mine = CategoryRegistry.incomeCategories().first.color.toARGB32();
      final available = CategoryColours.availableFor(
        kind: CategoryKind.income,
        existing: [CustomCategory(name: 'Allowance', colorValue: mine)],
        keepColour: mine,
      );

      expect(available, contains(mine));
    });

    test('the SAME colour is allowed on income and expense', () {
      // They are different charts, so there is no collision to avoid, and
      // forcing them apart would invent a rule nobody asked for.
      final shared = CategoryColours.swatches[1];
      final available = CategoryColours.availableFor(
        kind: CategoryKind.income,
        existing: [
          CustomCategory(
            name: 'Refund',
            colorValue: shared,
            kind: CategoryKind.expense,
          ),
        ],
      );

      expect(
        available,
        contains(shared),
        reason: 'an expense colour must not block the income picker',
      );
    });

    test('editing a category keeps its own colour available', () {
      // Otherwise opening a category and saving would silently move it.
      final mine = CategoryColours.swatches[2];
      final available = CategoryColours.availableFor(
        kind: CategoryKind.expense,
        existing: [CustomCategory(name: 'Coffee', colorValue: mine)],
        keepColour: mine,
      );

      expect(available, contains(mine));
    });

    test(
      'hand-picked swatches come before the other kind\'s built-in hues',
      () {
        // ORDER, because the two kinds do share a screen: a transaction search
        // result, a CSV export and a place's breakdown all show expense and
        // income rows in one list. Sharing the hues is deliberate and stays —
        // but the colour a picker puts in front of the user first must be one
        // that belongs to nobody, not one that already labels a built-in
        // category of the opposite kind.
        final swatchSet = CategoryColours.swatches.toSet();
        final expenseBuiltIns = {
          for (final meta in CategoryRegistry.expenseCategories())
            meta.color.toARGB32(),
        };
        final incomeBuiltIns = {
          for (final meta in CategoryRegistry.incomeCategories())
            meta.color.toARGB32(),
        };

        for (final kind in CategoryKind.values) {
          final available = CategoryColours.availableFor(kind: kind);
          final otherSide = kind == CategoryKind.expense
              ? incomeBuiltIns
              : expenseBuiltIns;

          // Stated so the ordering assertion cannot pass on an empty list.
          expect(available.where(swatchSet.contains), isNotEmpty);
          expect(available.where(otherSide.contains), isNotEmpty);

          var pastTheSwatches = false;
          for (final value in available) {
            if (swatchSet.contains(value)) {
              expect(
                pastTheSwatches,
                isFalse,
                reason:
                    'a hand-picked swatch is offered after a built-in hue, on '
                    'the ${kind.name} side',
              );
            } else {
              pastTheSwatches = true;
              expect(
                otherSide.contains(value),
                isTrue,
                reason:
                    'everything past the swatch block is the opposite kind\'s '
                    'built-ins, and this is neither',
              );
            }
          }
        }
      },
    );

    test('something is always offered', () {
      // A picker with nothing left in it would be a dead screen. The built-ins
      // are all fixed hexes and the swatch list is longer than they.
      for (final kind in CategoryKind.values) {
        expect(
          CategoryColours.availableFor(kind: kind),
          isNotEmpty,
          reason: 'the picker must never be empty',
        );
      }
    });
  });

  group('the palette rotates the built-in hues', () {
    List<CategoryMeta> allBuiltIns() => [
      ...CategoryRegistry.expenseCategories(),
      ...CategoryRegistry.suggestedExpenseTypes(),
      ...CategoryRegistry.incomeCategories(),
    ];

    /// The six specs the app ships, as real themes.
    ///
    /// A theme rather than a token bag, because the shift is computed from the
    /// `ColorScheme` the widgets actually see. Building a scheme by hand here
    /// would test the algorithm against an input the app never produces.
    List<ThemeData> themes() => [
      AppTheme.light(),
      AppTheme.darkFor(AppPalette.solitude),
      AppTheme.lightFor(AppPalette.catppuccin),
      AppTheme.darkFor(AppPalette.catppuccin),
      AppTheme.lightFor(AppPalette.dot),
      AppTheme.darkFor(AppPalette.gruvbox),
    ];

    /// Shortest way round the hue circle.
    double hueDistance(double a, double b) {
      final delta = (a - b).abs() % 360;
      return delta > 180 ? 360 - delta : delta;
    }

    test('a palette with a cast moves every built-in by exactly its shift', () {
      final shifting = themes()
          .map(
            (theme) => (
              theme: theme,
              shift: AppCategoryColour.hueShiftFor(theme.colorScheme),
            ),
          )
          .where((entry) => entry.shift.abs() > 2)
          .toList();

      expect(
        shifting,
        isNotEmpty,
        reason:
            'not one shipped palette asks for a hue shift, so this file would '
            'pass on a resolver that ignores the scheme entirely',
      );

      for (final entry in shifting) {
        final scheme = entry.theme.colorScheme;
        final surface = AppSurfaces.specFor(
          AppSurfaceTier.raised,
          scheme,
        ).color;
        final resolved = AppCategoryColour.allBuiltInOn(
          surface,
          scheme: scheme,
        );
        final off = <String>[];

        for (final meta in allBuiltIns()) {
          final base = HSLColor.fromColor(meta.color).hue;
          final drawn = HSLColor.fromColor(resolved[meta.name]!).hue;
          final delta = hueDistance(drawn, base + entry.shift);
          // A couple of degrees of slack for the 8-bit round trip through HSL,
          // which is what `.toColor()` costs. Low-saturation colours lose the
          // most resolution, so the check stays loose enough to be about the
          // shift rather than about the colour space.
          if (delta > 2.0) {
            off.add('${meta.name} ${delta.toStringAsFixed(2)} degrees');
          }
        }

        expect(
          off,
          isEmpty,
          reason:
              'on the ${scheme.brightness.name} scheme the shift is '
              '${entry.shift.toStringAsFixed(1)} degrees: ${off.join('; ')}',
        );
      }
    });

    test('the registry anchor asks for no shift', () {
      // The registry hexes were tuned against this warm ink; rotating them here
      // would move colours that already clear 3:1 on their own page. A dark
      // tone is a different colour with its own hue, so it gets its own shift.
      final anchorScheme = ColorScheme(
        brightness: Brightness.light,
        primary: AppCategoryColour.canonicalAnchor,
        onPrimary: const Color(0xFFFFFFFF),
        secondary: const Color(0xFF6B5646),
        onSecondary: const Color(0xFFFFFFFF),
        error: const Color(0xFFCF6679),
        onError: const Color(0xFF000000),
        surface: const Color(0xFFF8F1E5),
        onSurface: const Color(0xFF2B2722),
      );
      expect(AppCategoryColour.hueShiftFor(anchorScheme), closeTo(0, 0.001));
    });

    test('a grey palette asks for no shift at all', () {
      // Grey has a hue on the wheel, but following it would invent a cast the
      // palette does not have.
      const grey = ColorScheme(
        brightness: Brightness.dark,
        primary: Color(0xFF7A7A7A),
        onPrimary: Color(0xFFFFFFFF),
        secondary: Color(0xFF8C8C8C),
        onSecondary: Color(0xFFFFFFFF),
        error: Color(0xFFCF6679),
        onError: Color(0xFF000000),
        surface: Color(0xFF101010),
        onSurface: Color(0xFFEDEDED),
      );

      expect(AppCategoryColour.hueShiftFor(grey), 0);
    });

    test('the shift is clamped to 60 degrees in either direction', () {
      // A palette whose accent sits opposite the registry's warm brown would
      // otherwise rotate every category into a hue that means something else.
      final canonical = HSLColor.fromColor(AppCategoryColour.canonicalAnchor)
          .hue;

      for (final turn in [170.0, -170.0]) {
        final accent = HSLColor.fromAHSL(
          1,
          (canonical + turn) % 360,
          0.7,
          0.5,
        ).toColor();
        final scheme = ColorScheme(
          brightness: Brightness.dark,
          primary: accent,
          onPrimary: const Color(0xFFFFFFFF),
          secondary: accent,
          onSecondary: const Color(0xFFFFFFFF),
          error: const Color(0xFFCF6679),
          onError: const Color(0xFF000000),
          surface: const Color(0xFF101010),
          onSurface: const Color(0xFFEDEDED),
        );

        expect(
          AppCategoryColour.hueShiftFor(scheme),
          turn > 0 ? 60 : -60,
          reason: 'a $turn degree turn must stop at the clamp',
        );
      }
    });

    test('switching palette changes the answer on the SAME surface', () {
      // The cache used to be keyed by surface alone. With the palette now in the
      // answer, that key would keep serving the previous theme's hues and the
      // feature would look broken exactly where it matters most.
      const surface = Color(0xFFF6EFE6);
      final themesWithShift =
          themes()
              .map(
                (theme) => (
                  theme: theme,
                  shift: AppCategoryColour.hueShiftFor(theme.colorScheme),
                ),
              )
              .toList()
            ..sort((a, b) => a.shift.compareTo(b.shift));

      final low = themesWithShift.first;
      final high = themesWithShift.last;
      expect(
        (high.shift - low.shift).abs(),
        greaterThan(5),
        reason: 'two shipped palettes must disagree about the cast',
      );

      final a = AppCategoryColour.allBuiltInOn(
        surface,
        scheme: low.theme.colorScheme,
      );
      final b = AppCategoryColour.allBuiltInOn(
        surface,
        scheme: high.theme.colorScheme,
      );

      expect(a['Food'], isNot(b['Food']));
      // And the same question twice is still one answer.
      expect(
        AppCategoryColour.allBuiltInOn(surface, scheme: high.theme.colorScheme),
        b,
      );
    });

    test('the scheme-aware set keeps its contrast, separation and colour', () {
      // The shift is applied BEFORE the lightness pass, so every invariant the
      // resolver already promised has to survive it on every palette.
      final specs = [
        (
          'Dot light',
          AppPalettes.dotLight,
          AppTheme.lightFor(AppPalette.dot).colorScheme,
        ),
        (
          'Dot dark',
          AppPalettes.dotDark,
          AppTheme.darkFor(AppPalette.dot).colorScheme,
        ),
        (
          'Latte',
          AppPalettes.catppuccinLatte,
          AppTheme.lightFor(AppPalette.catppuccin).colorScheme,
        ),
        (
          'Mocha',
          AppPalettes.catppuccinMocha,
          AppTheme.darkFor(AppPalette.catppuccin).colorScheme,
        ),
        (
          'Solitude',
          AppPalettes.solitudeDark,
          AppTheme.darkFor(AppPalette.solitude).colorScheme,
        ),
        (
          'Gruvbox',
          AppPalettes.gruvboxDark,
          AppTheme.darkFor(AppPalette.gruvbox).colorScheme,
        ),
      ];

      for (final (name, spec, scheme) in specs) {
        // The page is the SCAFFOLD's colour (`spec.background`), not
        // `scheme.surface`: they are equal only in one light palette. The two
        // tiers come from the app's own mapping.
        for (final surface in [
          ('page', spec.background),
          ('flat', AppSurfaces.specFor(AppSurfaceTier.flat, scheme).color),
          ('raised', AppSurfaces.specFor(AppSurfaceTier.raised, scheme).color),
        ]) {
          final resolved = AppCategoryColour.allBuiltInOn(
            surface.$2,
            scheme: scheme,
          );
          final side = allBuiltIns();

          for (final meta in side) {
            final colour = resolved[meta.name]!;
            expect(
              _contrastRatio(colour, surface.$2),
              greaterThanOrEqualTo(3.0),
              reason: '${meta.name} on the ${surface.$1} surface of $name',
            );
            expect(
              HSVColor.fromColor(colour).saturation,
              greaterThan(0.05),
              reason:
                  '${meta.name} washed out to grey on ${surface.$1} in $name, '
                  'which is not what "follow the palette" means',
            );
          }

          final tooClose = <String>[];
          for (var i = 0; i < side.length; i++) {
            for (var j = i + 1; j < side.length; j++) {
              final distance = _colourDistance(
                resolved[side[i].name]!,
                resolved[side[j].name]!,
              );
              if (distance < 150) {
                tooClose.add(
                  '${side[i].name}/${side[j].name} '
                  '${distance.toStringAsFixed(0)}',
                );
              }
            }
          }
          expect(
            tooClose,
            isEmpty,
            reason:
                'on the ${surface.$1} surface of $name: ${tooClose.join('; ')}',
          );
        }
      }
    });

    test('a custom colour ignores the palette entirely', () {
      const picked = Color(0xFF7C3AED);
      final meta = CategoryRegistry.metaForCustom(
        const CustomCategory(
          name: 'Hobby',
          kind: CategoryKind.expense,
          colorValue: 0xFF7C3AED,
        ),
      );

      for (final theme in themes()) {
        final scheme = theme.colorScheme;
        final surface = AppSurfaces.specFor(
          AppSurfaceTier.raised,
          scheme,
        ).color;
        expect(
          AppCategoryColour.forMeta(meta, surface, scheme: scheme),
          picked,
        );
      }
    });
  });
}

/// WCAG relative luminance, then the ratio.
double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

/// Perceived colour distance, on the SAME measure `design_system_test.dart`
/// already uses.
///
/// The first version of this file invented an HSL distance instead — hue,
/// saturation and lightness weighted by hand — and it reported 175 expense-side
/// pairs as unseparated, including "Travel/Coffee 6". `design_system_test.dart`
/// passes today with the hexes as they are, so that formula was measuring
/// something the app has never claimed: two warm browns at the same lightness but
/// different RGB mixes are genuinely distinguishable on screen, and an HSL hue
/// distance calls them identical. A test for this must use the project's
/// measure or it fails the palette rather than testing it.
///
/// Luma-weighted, because the eye is most sensitive to green and least to blue.
double _colourDistance(Color a, Color b) {
  final dr = (a.r - b.r) * 255;
  final dg = (a.g - b.g) * 255;
  final db = (a.b - b.b) * 255;
  return dr * dr * 0.30 + dg * dg * 0.59 + db * db * 0.11;
}
