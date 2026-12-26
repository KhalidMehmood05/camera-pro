import 'package:flutter/material.dart';

import '../../settings/services/app_settings.dart';
import '../rendering/playing_card_widget.dart';
import '../widgets/card_picker.dart';

/// Concealed configuration. Reached only from the hidden access sequence
/// in the ordinary settings screen; nothing here is visible on the
/// camera UI.
///
/// Performance model (Below-style): the selected card appears at a fixed
/// frame when the physical card is presented over it; shake / volume /
/// double-tap (or an optional countdown) fires the change. No card
/// detection or tracking is involved.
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
              _preview(),
              _section('Performance'),
              SwitchListTile(
                title: const Text('Enable performance mode'),
                subtitle: const Text(
                  'Plain camera. Present the card over the frame and the '
                  'selected card appears in its place instantly.',
                ),
                value: s.magicEnabled,
                onChanged: (v) => s.update((x) => x.magicEnabled = v),
              ),
              SwitchListTile(
                title: const Text('After trigger, show the real card'),
                subtitle: const Text(
                  'Trigger removes the overlay and the real card shows. '
                  'Off changes the screen card to the card below instead.',
                ),
                value: s.revealShowsOriginal,
                onChanged: (v) => s.update((x) => x.revealShowsOriginal = v),
              ),
              SwitchListTile(
                title: const Text('Alignment guide corners'),
                subtitle: const Text(
                  'Subtle corner marks where the card should be aligned',
                ),
                value: s.showGuide,
                onChanged: (v) => s.update((x) => x.showGuide = v),
              ),
              SwitchListTile(
                title: const Text('Rotate card 180°'),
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
                title: 'Card after trigger (if not showing real card)',
                card: s.replacementCard,
                onChanged: (c) => s.update((x) => x.replacementCardId = c.id),
              ),
              SwitchListTile(
                title: const Text('After trigger, show card back'),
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
              SwitchListTile(
                title: const Text('Shake to trigger'),
                subtitle: const Text('Shake the card/phone once presented'),
                value: s.shakeTriggerEnabled,
                onChanged: (v) => s.update((x) => x.shakeTriggerEnabled = v),
              ),
              SwitchListTile(
                title: const Text('Volume keys'),
                subtitle: const Text(
                  'Volume up: show card / fire trigger. '
                  'Volume down: hide and reset.',
                ),
                value: s.volumeTriggerEnabled,
                onChanged: (v) => s.update((x) => x.volumeTriggerEnabled = v),
              ),
              SwitchListTile(
                title: const Text('Double-tap screen'),
                value: s.tapTriggerEnabled,
                onChanged: (v) => s.update((x) => x.tapTriggerEnabled = v),
              ),
              SwitchListTile(
                title: const Text('Automatic countdown'),
                subtitle: const Text(
                  'Fire automatically after the card is presented',
                ),
                value: s.countdownEnabled,
                onChanged: (v) => s.update((x) => x.countdownEnabled = v),
              ),
              if (s.countdownEnabled)
                _slider(
                  label: 'Countdown duration',
                  value: s.countdownSeconds,
                  min: 0.5,
                  max: 15,
                  divisions: 29,
                  display: '${s.countdownSeconds.toStringAsFixed(1)} s',
                  onChanged: (v) => s.update((x) => x.countdownSeconds = v),
                ),
              _section('Frame'),
              _slider(
                label: 'Card size',
                value: s.frameWidthFraction,
                min: 0.35,
                max: 0.9,
                divisions: 22,
                display: '${(s.frameWidthFraction * 100).round()}%',
                onChanged: (v) => s.update((x) => x.frameWidthFraction = v),
              ),
              _slider(
                label: 'Frame vertical position',
                value: s.frameCenterY,
                min: 0.25,
                max: 0.7,
                divisions: 18,
                display: '${(s.frameCenterY * 100).round()}%',
                onChanged: (v) => s.update((x) => x.frameCenterY = v),
              ),
              _slider(
                label: 'Frame horizontal position',
                value: s.frameCenterX,
                min: 0.3,
                max: 0.7,
                divisions: 16,
                display: '${(s.frameCenterX * 100).round()}%',
                onChanged: (v) => s.update((x) => x.frameCenterX = v),
              ),
              _slider(
                label: 'Presentation sensitivity',
                value: s.presenceSensitivity,
                min: 0,
                max: 1,
                divisions: 20,
                display: '${(s.presenceSensitivity * 100).round()}%',
                onChanged: (v) =>
                    s.update((x) => x.presenceSensitivity = v),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'How easily covering the frame counts as presenting the '
                  'card. Raise it if the card does not appear; lower it if '
                  'it appears with nothing presented.',
                  style: TextStyle(color: Colors.white54, fontSize: 13),
                ),
              ),
              _section('Tuning'),
              SwitchListTile(
                title: const Text('Show diagnostics'),
                subtitle: const Text(
                  'Frame outline and presence values on the camera screen. '
                  'Turn off before performing.',
                ),
                value: s.showDiagnostics,
                onChanged: (v) => s.update((x) => x.showDiagnostics = v),
              ),
              _slider(
                label: 'Sensing rate',
                value: s.processingFps.toDouble(),
                min: 4,
                max: 24,
                divisions: 20,
                display: '${s.processingFps} fps',
                onChanged: (v) =>
                    s.update((x) => x.processingFps = v.round()),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _preview() {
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
