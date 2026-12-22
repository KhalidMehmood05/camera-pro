import 'package:flutter/material.dart';

import '../../magic/screens/magic_settings_screen.dart';
import '../services/app_settings.dart';

/// Ordinary camera settings. The concealed configuration is reached by
/// tapping the version row seven times - the same pattern Android itself
/// uses for developer options, so it reads as unremarkable.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.settings});

  final AppSettings settings;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int _versionTaps = 0;
  DateTime? _lastTap;

  void _onVersionTap() {
    final now = DateTime.now();
    if (_lastTap == null ||
        now.difference(_lastTap!) > const Duration(seconds: 2)) {
      _versionTaps = 0;
    }
    _lastTap = now;
    _versionTaps++;
    if (_versionTaps >= 7) {
      _versionTaps = 0;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MagicSettingsScreen(settings: widget.settings),
        ),
      );
    }
  }

  static const _resolutions = [
    'Medium (720p)',
    'High (1080p)',
    'Very high',
    'Ultra high',
    'Maximum',
  ];

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    return Scaffold(
      appBar: AppBar(title: const Text('Camera settings')),
      body: AnimatedBuilder(
        animation: s,
        builder: (context, _) => ListView(
          children: [
            _section('Photo'),
            ListTile(
              leading: const Icon(Icons.high_quality_outlined),
              title: const Text('Photo resolution'),
              subtitle: const Text('Higher resolutions use more storage'),
              trailing: DropdownButton<int>(
                value: s.resolutionIndex.clamp(0, _resolutions.length - 1),
                dropdownColor: const Color(0xFF1C1E21),
                items: [
                  for (var i = 0; i < _resolutions.length; i++)
                    DropdownMenuItem(value: i, child: Text(_resolutions[i])),
                ],
                onChanged: (v) {
                  if (v != null) s.update((x) => x.resolutionIndex = v);
                },
              ),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.photo_library_outlined),
              title: const Text('Save to gallery'),
              subtitle: const Text('Save photos to the Camera Pro album'),
              value: s.saveToGallery,
              onChanged: (v) => s.update((x) => x.saveToGallery = v),
            ),
            _section('Preview'),
            SwitchListTile(
              secondary: const Icon(Icons.grid_3x3),
              title: const Text('Grid lines'),
              subtitle: const Text('Rule-of-thirds composition guide'),
              value: s.showGrid,
              onChanged: (v) => s.update((x) => x.showGrid = v),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.flip),
              title: const Text('Mirror front camera'),
              subtitle: const Text('Preview behaves like a mirror'),
              value: s.mirrorFrontCamera,
              onChanged: (v) => s.update((x) => x.mirrorFrontCamera = v),
            ),
            _section('About'),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Camera Pro'),
              subtitle: const Text('Version 1.0.0'),
              onTap: _onVersionTap,
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 28, 16, 6),
        child: Text(
          title.toUpperCase(),
          style: const TextStyle(
            color: Color(0xFFFFC24B),
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.4,
          ),
        ),
      );
}
