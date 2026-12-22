import 'package:flutter/material.dart';

import '../../settings/services/app_settings.dart';
import '../rendering/playing_card_widget.dart';
import '../widgets/card_picker.dart';

/// Concealed configuration. Reached only from the hidden access sequence in
/// the ordinary settings screen; nothing here is visible on the camera UI.
class MagicSettingsScreen extends StatelessWidget {
  const MagicSettingsScreen({super.key, required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Advanced')),
      body: AnimatedBuilder(
        animation: settings,
        builder: (context, _) {
          final s = settings;
          return ListView(
            padding: const EdgeInsets.only(bottom: 40),
            children: [
              _preview(context),
              _section('General'),
              SwitchListTile(
                title: const Text('Enable performance mode'),
                subtitle: const Text(
                  'Card tracking and replacement on the camera screen',
                ),
                value: s.magicEnabled,
                onChanged: (v) => s.update((x) => x.magicEnabled = v),
              ),
              SwitchListTile(
                title: const Text('Card tracking'),
                value: s.trackingEnabled,
                onChanged: s.magicEnabled
                    ? (v) => s.update((x) => x.trackingEnabled = v)
                    : null,
              ),
              SwitchListTile(
                title: const Text('Card overlay'),
                value: s.overlayEnabled,
                onChanged: s.magicEnabled
                    ? (v) => s.update((x) => x.overlayEnabled = v)
                    : null,
              ),
              SwitchListTile(
                title: const Text('After trigger, show the real card'),
                subtitle: const Text(
                  'The selected card is shown while the card is presented; '
                  'when the trigger fires the overlay disappears and the '
                  'real card shows. Off draws the replacement card instead.',
                ),
                value: s.revealShowsOriginal,
                onChanged: (v) =>
                    s.update((x) => x.revealShowsOriginal = v),
              ),
              SwitchListTile(
                title: const Text('Show diagnostics'),
                subtitle: const Text(
                  'Draws tracked corners and confidence on the camera '
                  'screen for tuning. Turn off before performing.',
                ),
                value: s.showDiagnostics,
                onChanged: (v) => s.update((x) => x.showDiagnostics = v),
              ),
              SwitchListTile(
                title: const Text('Rotate replacement 180°'),
                subtitle: const Text('For cards presented upside down'),
                value: s.overlayFlip180,
                onChanged: (v) => s.update((x) => x.overlayFlip180 = v),
              ),
              _section('Cards'),
              CardChoiceTile(
                title: 'Card shown on screen',
                card: s.originalCard,
                onChanged: (c) => s.update((x) => x.originalCardId = c.id),
              ),
              CardChoiceTile(
                title: 'Card after trigger (optional)',
                card: s.replacementCard,
                onChanged: (c) =>
                    s.update((x) => x.replacementCardId = c.id),
              ),
              SwitchListTile(
                title: const Text('Reveal as card back'),
                value: s.revealAsBack,
                onChanged: (v) => s.update((x) => x.revealAsBack = v),
              ),
              if (s.revealAsBack)
                SwitchListTile(
                  title: const Text('Red card back'),
                  value: s.backIsRed,
                  onChanged: (v) => s.update((x) => x.backIsRed = v),
                ),
              _section('Trigger'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<TriggerMode>(
                  segments: const [
                    ButtonSegment(
                      value: TriggerMode.countdown,
                      label: Text('Countdown'),
                      icon: Icon(Icons.timer_outlined),
                    ),
                    ButtonSegment(
                      value: TriggerMode.movement,
                      label: Text('Movement'),
                      icon: Icon(Icons.open_with),
                    ),
                  ],
                  selected: {s.triggerMode},
                  onSelectionChanged: (sel) =>
                      s.update((x) => x.triggerMode = sel.first),
                ),
              ),
              if (s.triggerMode == TriggerMode.countdown) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final seconds in [1.0, 2.0, 3.0, 5.0, 10.0])
                        ChoiceChip(
                          label: Text('${seconds.toInt()}s'),
                          selected: s.countdownSeconds == seconds,
                          onSelected: (_) =>
                              s.update((x) => x.countdownSeconds = seconds),
                        ),
                    ],
                  ),
                ),
                _slider(
                  label: 'Countdown duration',
                  value: s.countdownSeconds,
                  min: 0.5,
                  max: 15,
                  divisions: 29,
                  display: '${s.countdownSeconds.toStringAsFixed(1)} s',
                  onChanged: (v) => s.update((x) => x.countdownSeconds = v),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'The countdown starts automatically once the card is '
                    'tracked steadily, and resets if the card is lost.',
                    style: TextStyle(color: Colors.white54, fontSize: 13),
                  ),
                ),
              ] else ...[
                ListTile(
                  title: const Text('Movement direction'),
                  trailing: DropdownButton<MovementDirection>(
                    value: s.movementDirection,
                    dropdownColor: const Color(0xFF1C1E21),
                    items: const [
                      DropdownMenuItem(
                        value: MovementDirection.any,
                        child: Text('Any direction'),
                      ),
                      DropdownMenuItem(
                        value: MovementDirection.left,
                        child: Text('Left'),
                      ),
                      DropdownMenuItem(
                        value: MovementDirection.right,
                        child: Text('Right'),
                      ),
                      DropdownMenuItem(
                        value: MovementDirection.up,
                        child: Text('Up'),
                      ),
                      DropdownMenuItem(
                        value: MovementDirection.down,
                        child: Text('Down'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        s.update((x) => x.movementDirection = v);
                      }
                    },
                  ),
                ),
                _slider(
                  label: 'Movement sensitivity',
                  value: s.movementSensitivity,
                  min: 0,
                  max: 1,
                  divisions: 20,
                  display: '${(s.movementSensitivity * 100).round()}%',
                  onChanged: (v) =>
                      s.update((x) => x.movementSensitivity = v),
                ),
                _slider(
                  label: 'Minimum movement distance',
                  value: s.movementDistance,
                  min: 0.02,
                  max: 0.25,
                  divisions: 23,
                  display: '${(s.movementDistance * 100).round()}% of frame',
                  onChanged: (v) => s.update((x) => x.movementDistance = v),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'Move the card deliberately to transform it. A second '
                    'movement after the cooldown transforms it back.',
                    style: TextStyle(color: Colors.white54, fontSize: 13),
                  ),
                ),
              ],
              _slider(
                label: 'Trigger cooldown',
                value: s.cooldownSeconds,
                min: 0.3,
                max: 5,
                divisions: 47,
                display: '${s.cooldownSeconds.toStringAsFixed(1)} s',
                onChanged: (v) => s.update((x) => x.cooldownSeconds = v),
              ),
              _section('Tracking'),
              _slider(
                label: 'Detection confidence',
                value: s.detectionConfidence,
                min: 0.2,
                max: 0.85,
                divisions: 26,
                display: '${(s.detectionConfidence * 100).round()}%',
                onChanged: (v) => s.update((x) => x.detectionConfidence = v),
              ),
              _slider(
                label: 'Smoothing',
                value: s.smoothing,
                min: 0,
                max: 0.95,
                divisions: 19,
                display: '${(s.smoothing * 100).round()}%',
                onChanged: (v) => s.update((x) => x.smoothing = v),
              ),
              _slider(
                label: 'Lost-card timeout',
                value: s.lostTimeoutSeconds,
                min: 0.5,
                max: 8,
                divisions: 30,
                display: '${s.lostTimeoutSeconds.toStringAsFixed(1)} s',
                onChanged: (v) => s.update((x) => x.lostTimeoutSeconds = v),
              ),
              SwitchListTile(
                title: const Text('Automatic reacquisition'),
                subtitle: const Text(
                  'Reset the effect after the card is lost, ready for the '
                  'next performance',
                ),
                value: s.autoReacquire,
                onChanged: (v) => s.update((x) => x.autoReacquire = v),
              ),
              _section('Performance'),
              _slider(
                label: 'Processing rate',
                value: s.processingFps.toDouble(),
                min: 4,
                max: 24,
                divisions: 20,
                display: '${s.processingFps} fps',
                onChanged: (v) =>
                    s.update((x) => x.processingFps = v.round()),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Lower rates save battery and reduce heat; higher rates '
                  'track fast movement more tightly. Camera resolution is '
                  'set in the main camera settings.',
                  style: TextStyle(color: Colors.white54, fontSize: 13),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _preview(BuildContext context) {
    final s = settings;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 92,
            height: 128,
            child: PlayingCardWidget(card: s.originalCard),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: Icon(Icons.arrow_forward, color: Colors.white54),
          ),
          SizedBox(
            width: 92,
            height: 128,
            child: PlayingCardWidget(
              card: s.replacementCard,
              faceDown: s.revealAsBack,
              backIsRed: s.backIsRed,
            ),
          ),
        ],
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

  Widget _slider({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required String display,
    required ValueChanged<double> onChanged,
  }) {
    return ListTile(
      title: Row(
        children: [
          Expanded(child: Text(label)),
          Text(display, style: const TextStyle(color: Colors.white54)),
        ],
      ),
      subtitle: Slider(
        value: value.clamp(min, max),
        min: min,
        max: max,
        divisions: divisions,
        onChanged: onChanged,
      ),
    );
  }
}
