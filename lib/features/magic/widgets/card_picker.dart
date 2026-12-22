import 'package:flutter/material.dart';

import '../models/playing_card.dart';
import '../rendering/playing_card_widget.dart';

/// Full 52-card selection grid, grouped by suit.
class CardPickerScreen extends StatelessWidget {
  const CardPickerScreen({
    super.key,
    required this.title,
    required this.selectedId,
  });

  final String title;
  final String selectedId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          for (final suit in Suit.values) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
              child: Text(
                '${suit.symbol}  ${suit.label}',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: suit.isRed
                      ? const Color(0xFFFF7A72)
                      : Colors.white,
                ),
              ),
            ),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                childAspectRatio: 0.72,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemCount: 13,
              itemBuilder: (context, i) {
                final card = PlayingCard(Rank.values[i], suit);
                final selected = card.id == selectedId;
                return GestureDetector(
                  onTap: () => Navigator.of(context).pop(card),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: selected
                            ? const Color(0xFFFFC24B)
                            : Colors.transparent,
                        width: 3,
                      ),
                    ),
                    padding: const EdgeInsets.all(2),
                    child: PlayingCardWidget(card: card),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// Compact row showing a chosen card, tapping opens the picker.
class CardChoiceTile extends StatelessWidget {
  const CardChoiceTile({
    super.key,
    required this.title,
    required this.card,
    required this.onChanged,
  });

  final String title;
  final PlayingCard card;
  final ValueChanged<PlayingCard> onChanged;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(title),
      subtitle: Text(card.label),
      trailing: SizedBox(
        width: 38,
        height: 53,
        child: PlayingCardWidget(card: card),
      ),
      onTap: () async {
        final picked = await Navigator.of(context).push<PlayingCard>(
          MaterialPageRoute(
            builder: (_) =>
                CardPickerScreen(title: title, selectedId: card.id),
          ),
        );
        if (picked != null) onChanged(picked);
      },
    );
  }
}
