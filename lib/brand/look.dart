import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ink.dart';

ThemeData appLook() {
  const scheme = ColorScheme.dark(
    surface: Pigment.paper,
    primary: Pigment.olive,
    onPrimary: Pigment.navy,
    secondary: Pigment.clay,
    onSecondary: Pigment.navy,
    onSurface: Pigment.ink,
    error: Pigment.danger,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: Pigment.paper,
    appBarTheme: const AppBarTheme(
      centerTitle: false,
      backgroundColor: Pigment.paper,
      foregroundColor: Pigment.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light,
    ),
    cardTheme: CardThemeData(
      color: Pigment.card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Pigment.mist),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Pigment.olive,
        foregroundColor: Pigment.navy,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Pigment.ink,
        side: const BorderSide(color: Pigment.mist),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: Pigment.olive,
      inactiveTrackColor: Pigment.mist,
      thumbColor: Pigment.clay,
      overlayColor: Pigment.olive.withValues(alpha: 0.2),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return Pigment.navy;
        return Pigment.mute;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return Pigment.olive;
        return Pigment.mist;
      }),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Pigment.cardElevated,
      selectedColor: Pigment.olive.withValues(alpha: 0.22),
      side: const BorderSide(color: Pigment.mist),
      labelStyle: const TextStyle(color: Pigment.ink, fontSize: 13),
      secondaryLabelStyle: const TextStyle(
        color: Pigment.olive,
        fontWeight: FontWeight.w700,
        fontSize: 13,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Pigment.navy,
      indicatorColor: Pigment.olive.withValues(alpha: 0.18),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? Pigment.olive : Pigment.mute,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return const IconThemeData(color: Pigment.olive);
        }
        return const IconThemeData(color: Pigment.mute);
      }),
    ),
    dividerColor: Pigment.mist,
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Pigment.cardElevated,
      contentTextStyle: TextStyle(color: Pigment.ink),
    ),
    textTheme: Typography.whiteCupertino.apply(
      bodyColor: Pigment.ink,
      displayColor: Pigment.ink,
    ),
  );
}
