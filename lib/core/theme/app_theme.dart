import 'package:flutter/material.dart';

class AppTheme {
  static ThemeData get dark {
    const scheme = ColorScheme.dark(
      primary: Colors.white,
      secondary: Color(0xFFFFC24B),
      surface: Color(0xFF111214),
      onSurface: Colors.white,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.black,
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF111214),
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.black : Colors.grey,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? const Color(0xFFFFC24B)
              : const Color(0xFF33363B),
        ),
      ),
      sliderTheme: const SliderThemeData(
        activeTrackColor: Color(0xFFFFC24B),
        thumbColor: Colors.white,
        inactiveTrackColor: Color(0xFF33363B),
      ),
      listTileTheme: const ListTileThemeData(
        textColor: Colors.white,
        iconColor: Colors.white70,
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: Color(0xFF232529),
        contentTextStyle: TextStyle(color: Colors.white),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
