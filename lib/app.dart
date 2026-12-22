import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'features/camera/screens/camera_screen.dart';
import 'features/settings/services/app_settings.dart';

class CameraProApp extends StatelessWidget {
  const CameraProApp({super.key, required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Camera Pro',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      home: CameraScreen(settings: settings),
    );
  }
}
