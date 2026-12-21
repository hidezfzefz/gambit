import 'package:dartchess/dartchess.dart';

/// Built-in endgame drills played against the engine.
class EndgameDrill {
  const EndgameDrill({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.fen,
    required this.userSide,
    required this.goal,
    required this.tips,
    required this.category,
    this.isDrawDrill = false,
  });

  final String id;
  final String name;
  final String subtitle;
  final String fen;

  /// Side the human plays.
  final Side userSide;

  /// What the human must achieve, e.g. "Promote the pawn".
  final String goal;
  final List<String> tips;
  final String category;

  /// True when the goal is to hold a draw against the engine.
  final bool isDrawDrill;

  static const List<EndgameDrill> allDrills = [
    EndgameDrill(
      id: 'kp-opposition',
      name: 'King + Pawn: Take the Opposition',
      subtitle: 'K+P vs K · winning technique',
      category: 'King + Pawn',
      fen: '8/4k3/8/4K3/4P3/8/8/8 w - - 0 1',
      userSide: Side.white,
      goal: 'Promote the pawn or checkmate. Use your king to win the opposition and escort the pawn.',
      tips: [
        'Put your king in front of the pawn, not beside it.',
        'When the kings face each other, the player who does NOT have to move has the opposition.',
        'If the defender steps in front of the pawn, step your king up beside it and gain the opposition again.',
      ],
    ),
    EndgameDrill(
      id: 'kp-key-squares',
      name: 'King + Pawn: Key Squares',
      subtitle: 'K+P vs K · breakthrough',
      category: 'King + Pawn',
      fen: '8/8/4k3/8/4P3/4K3/8/8 w - - 0 1',
      userSide: Side.white,
      goal: 'Reach a key square (two ranks ahead of the pawn) and promote.',
      tips: [
        'With the pawn on the fourth rank, the key squares are two ranks ahead.',
        'Shouldering the defending king away is often better than pushing the pawn immediately.',
        'Do not push the pawn too early — the king leads the way.',
      ],
    ),
    EndgameDrill(
      id: 'lucena',
      name: 'Lucena Position',
      subtitle: 'Rook + Pawn vs Rook · win it',
      category: 'Rook Endgames',
      fen: '3K4/3P4/3k4/8/8/8/1r6/4R3 w - - 0 1',
      userSide: Side.white,
      goal: 'Build the bridge and promote. Use your rook to shield your king from checks.',
      tips: [
        'Place your rook on the fourth rank to cut off the defending king.',
        'Then move your king out from in front of the pawn.',
        'When the defender checks from the side, block with your rook — that is the "bridge".',
        'Trade rooks if offered, or queen the pawn once the checks run out.',
      ],
    ),
    EndgameDrill(
      id: 'philidor',
      name: 'Philidor Defense',
      subtitle: 'Rook + Pawn vs Rook · hold the draw',
      category: 'Rook Endgames',
      fen: '4k3/8/4r3/4K3/4P3/8/8/R7 w - - 0 1',
      userSide: Side.black,
      goal: 'Hold the draw as Black. Keep your rook on the third rank in front of the pawn until the pawn advances.',
      tips: [
        'Keep your rook on the third rank to stop the enemy king from advancing.',
        'When the pawn moves forward, check from behind with your rook.',
        'Keep your king in front of the pawn and never let the enemy king reach the sixth rank in front of it.',
      ],
      isDrawDrill: true,
    ),
  ];

  static EndgameDrill byId(String id) => allDrills.firstWhere(
        (d) => d.id == id,
        orElse: () => allDrills.first,
      );
}
