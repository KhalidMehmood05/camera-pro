/// A standard playing card: one of 13 ranks in one of 4 suits (52 total).
enum Suit {
  hearts('Hearts', '♥', true),
  diamonds('Diamonds', '♦', true),
  clubs('Clubs', '♣', false),
  spades('Spades', '♠', false);

  const Suit(this.label, this.symbol, this.isRed);
  final String label;
  final String symbol;
  final bool isRed;
}

enum Rank {
  ace('Ace', 'A', 1),
  two('2', '2', 2),
  three('3', '3', 3),
  four('4', '4', 4),
  five('5', '5', 5),
  six('6', '6', 6),
  seven('7', '7', 7),
  eight('8', '8', 8),
  nine('9', '9', 9),
  ten('10', '10', 10),
  jack('Jack', 'J', 11),
  queen('Queen', 'Q', 12),
  king('King', 'K', 13);

  const Rank(this.label, this.shortLabel, this.value);
  final String label;
  final String shortLabel;
  final int value;
  bool get isFace => value >= 11;
}

class PlayingCard {
  const PlayingCard(this.rank, this.suit);
  final Rank rank;
  final Suit suit;

  /// Stable id, e.g. `ace_spades`, `king_hearts`, `10_clubs`.
  String get id => '${rank.name}_${suit.name}';
  String get label => '${rank.label} of ${suit.label}';
  String get shortLabel => '${rank.shortLabel}${suit.symbol}';

  static PlayingCard fromId(String? id, {PlayingCard? fallback}) {
    for (final card in deck) {
      if (card.id == id) return card;
    }
    return fallback ?? deck.first;
  }

  /// The complete standard 52-card deck, suit by suit, Ace through King.
  static const List<PlayingCard> deck = [
    PlayingCard(Rank.ace, Suit.spades),
    PlayingCard(Rank.two, Suit.spades),
    PlayingCard(Rank.three, Suit.spades),
    PlayingCard(Rank.four, Suit.spades),
    PlayingCard(Rank.five, Suit.spades),
    PlayingCard(Rank.six, Suit.spades),
    PlayingCard(Rank.seven, Suit.spades),
    PlayingCard(Rank.eight, Suit.spades),
    PlayingCard(Rank.nine, Suit.spades),
    PlayingCard(Rank.ten, Suit.spades),
    PlayingCard(Rank.jack, Suit.spades),
    PlayingCard(Rank.queen, Suit.spades),
    PlayingCard(Rank.king, Suit.spades),
    PlayingCard(Rank.ace, Suit.hearts),
    PlayingCard(Rank.two, Suit.hearts),
    PlayingCard(Rank.three, Suit.hearts),
    PlayingCard(Rank.four, Suit.hearts),
    PlayingCard(Rank.five, Suit.hearts),
    PlayingCard(Rank.six, Suit.hearts),
    PlayingCard(Rank.seven, Suit.hearts),
    PlayingCard(Rank.eight, Suit.hearts),
    PlayingCard(Rank.nine, Suit.hearts),
    PlayingCard(Rank.ten, Suit.hearts),
    PlayingCard(Rank.jack, Suit.hearts),
    PlayingCard(Rank.queen, Suit.hearts),
    PlayingCard(Rank.king, Suit.hearts),
    PlayingCard(Rank.ace, Suit.diamonds),
    PlayingCard(Rank.two, Suit.diamonds),
    PlayingCard(Rank.three, Suit.diamonds),
    PlayingCard(Rank.four, Suit.diamonds),
    PlayingCard(Rank.five, Suit.diamonds),
    PlayingCard(Rank.six, Suit.diamonds),
    PlayingCard(Rank.seven, Suit.diamonds),
    PlayingCard(Rank.eight, Suit.diamonds),
    PlayingCard(Rank.nine, Suit.diamonds),
    PlayingCard(Rank.ten, Suit.diamonds),
    PlayingCard(Rank.jack, Suit.diamonds),
    PlayingCard(Rank.queen, Suit.diamonds),
    PlayingCard(Rank.king, Suit.diamonds),
    PlayingCard(Rank.ace, Suit.clubs),
    PlayingCard(Rank.two, Suit.clubs),
    PlayingCard(Rank.three, Suit.clubs),
    PlayingCard(Rank.four, Suit.clubs),
    PlayingCard(Rank.five, Suit.clubs),
    PlayingCard(Rank.six, Suit.clubs),
    PlayingCard(Rank.seven, Suit.clubs),
    PlayingCard(Rank.eight, Suit.clubs),
    PlayingCard(Rank.nine, Suit.clubs),
    PlayingCard(Rank.ten, Suit.clubs),
    PlayingCard(Rank.jack, Suit.clubs),
    PlayingCard(Rank.queen, Suit.clubs),
    PlayingCard(Rank.king, Suit.clubs),
  ];

  @override
  bool operator ==(Object other) =>
      other is PlayingCard && other.rank == rank && other.suit == suit;
  @override
  int get hashCode => Object.hash(rank, suit);
  @override
  String toString() => label;
}
