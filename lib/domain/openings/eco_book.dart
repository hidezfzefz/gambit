/// One opening line in the built-in ECO book.
///
/// [moves] are SAN without move numbers or check suffixes. The book is a
/// curated set of principal theoretical lines (one or two per major opening),
/// not the full 10,000-line ECO volume: it is designed to recognise the
/// openings club players actually meet and to power the opening trainer.
class EcoLine {
  const EcoLine(this.code, this.name, this.moves);

  final String code;
  final String name;
  final List<String> moves;

  int get plies => moves.length;

  String get display => '$code · $name';

  /// First move in the line, e.g. `e4`.
  String get firstMove => moves.first;
}

/// Result of looking a move sequence up in the book.
class OpeningMatch {
  const OpeningMatch({required this.line, required this.pliesMatched});

  final EcoLine line;

  /// How many plies of the game matched the line.
  final int pliesMatched;

  bool get isCompleteLine => pliesMatched >= line.moves.length;

  String get label => line.display;
}

/// Built-in ECO opening book and the matching logic used everywhere.
abstract final class EcoBook {
  static List<String> normalizeMoves(Iterable<String> sans) => sans.map(normalizeSan).toList();

  /// Normalises SAN for book comparison (no check marks, no `=`).
  static String normalizeSan(String san) {
    var s = san.trim();
    s = s.replaceAll('0-0-0', 'O-O-O').replaceAll('0-0', 'O-O');
    s = s.replaceAll('=', '');
    s = s.replaceAll(RegExp(r'[+#!?]+$'), '');
    return s;
  }

  static bool _matches(List<String> norm, List<String> line, int length) {
    if (norm.length < length) return false;
    for (var i = 0; i < length; i++) {
      if (norm[i] != normalizeSan(line[i])) return false;
    }
    return true;
  }

  /// The deepest book line that is a prefix of [sanMoves], if any.
  static EcoLine? deepest(List<String> sanMoves) {
    final norm = normalizeMoves(sanMoves);
    EcoLine? best;
    for (final line in all) {
      if (line.moves.length > norm.length) continue;
      if (_matches(norm, line.moves, line.moves.length)) {
        if (best == null || line.moves.length > best.moves.length) best = line;
      }
    }
    return best;
  }

  /// The deepest opening name for [sanMoves] (even when the game has already
  /// left the book, the last known opening is still the opening that was
  /// played).
  static OpeningMatch? match(List<String> sanMoves) {
    final line = deepest(sanMoves);
    if (line == null) return null;
    return OpeningMatch(line: line, pliesMatched: line.moves.length);
  }

  /// True while [sanMoves] is still a prefix of at least one book line.
  /// An empty move list is in the book.
  static bool isInBook(List<String> sanMoves) {
    final norm = normalizeMoves(sanMoves);
    if (norm.isEmpty) return true;
    for (final line in all) {
      if (norm.length <= line.moves.length && _matches(norm, line.moves, norm.length)) {
        return true;
      }
    }
    return false;
  }

  /// True if [san] is a book move in the position after [sanMoves].
  static bool isBookMove(List<String> sanMoves, String san) {
    final next = normalizeSan(san);
    return bookReplies(sanMoves).contains(next);
  }

  /// All book lines that continue the position after [sanMoves].
  static List<EcoLine> continuations(List<String> sanMoves) {
    final norm = normalizeMoves(sanMoves);
    return all
        .where((line) => norm.length < line.moves.length && _matches(norm, line.moves, norm.length))
        .toList(growable: false);
  }

  /// Distinct book moves available after [sanMoves], in order of popularity
  /// (order of appearance in the book).
  static List<String> bookReplies(List<String> sanMoves) {
    final norm = normalizeMoves(sanMoves);
    final replies = <String>[];
    for (final line in all) {
      if (norm.length < line.moves.length && _matches(norm, line.moves, norm.length)) {
        final next = normalizeSan(line.moves[norm.length]);
        if (!replies.contains(next)) replies.add(next);
      }
    }
    return replies;
  }

  /// Opening lines whose name contains [query] (case-insensitive).
  static List<EcoLine> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return all;
    return all
        .where((l) => l.name.toLowerCase().contains(q) || l.code.toLowerCase() == q)
        .toList(growable: false);
  }

  static EcoLine? byName(String name) {
    for (final line in all) {
      if (line.name == name) return line;
    }
    return null;
  }

  /// Finds the line a player should train for a given SAN sequence: the
  /// deepest matching line, or the first continuation when still in book.
  static EcoLine? trainingLine(List<String> sanMoves) {
    final direct = deepest(sanMoves);
    if (direct != null) return direct;
    final cont = continuations(sanMoves);
    return cont.isEmpty ? null : cont.first;
  }

  /// Curated ECO book. Lines are validated at test time by replaying every
  /// move with `dartchess`.
  static const List<EcoLine> all = [
    // ── A: Flank openings ────────────────────────────────────────────────
    EcoLine('A00', 'Polish (Sokolsky) Opening', ['b4', 'e5', 'Bb2', 'Bxb4', 'Bxe5', 'Nf6', 'Nf3', 'Nc6', 'Bb2', 'O-O', 'e3', 'd5']),
    EcoLine('A00', 'Van\'t Kruijs Opening', ['e3', 'e5', 'd4', 'exd4', 'exd4', 'd5', 'Nf3', 'Nf6', 'Bd3', 'Bd6', 'O-O', 'O-O']),
    EcoLine('A00', 'Grob Attack', ['g4', 'd5', 'Bg2', 'c6', 'h3', 'Nf6', 'd4', 'Bf5']),
    EcoLine('A01', 'Nimzo-Larsen Attack', ['b3', 'e5', 'Bb2', 'Nc6', 'e3', 'd5', 'Bb5', 'Bd6', 'Nf3', 'Qe7', 'O-O', 'Nf6']),
    EcoLine('A02', 'Bird\'s Opening', ['f4', 'd5', 'Nf3', 'Nf6', 'e3', 'g6', 'Be2', 'Bg7', 'O-O', 'O-O', 'd3', 'c5']),
    EcoLine('A04', 'Réti Opening', ['Nf3', 'd5', 'c4', 'e6', 'g3', 'Nf6', 'Bg2', 'Be7', 'O-O', 'O-O', 'b3', 'c5', 'Bb2', 'Nc6', 'e3', 'b6']),
    EcoLine('A05', 'Réti Opening', ['Nf3', 'Nf6', 'c4', 'e6', 'g3', 'd5', 'Bg2', 'Be7', 'O-O', 'O-O', 'b3', 'b6', 'Bb2', 'Bb7']),
    EcoLine('A07', 'King\'s Indian Attack', ['Nf3', 'd5', 'g3', 'Nf6', 'Bg2', 'c5', 'O-O', 'Nc6', 'd3', 'e6', 'Nbd2', 'Be7', 'e4', 'O-O', 'Re1', 'b5']),
    EcoLine('A10', 'English Opening', ['c4', 'e6', 'Nc3', 'Nf6', 'Nf3', 'b6', 'g3', 'Bb7', 'Bg2', 'Be7', 'O-O', 'O-O', 'd4', 'Ne4']),
    EcoLine('A15', 'English, Anglo-Indian Defense', ['c4', 'Nf6', 'Nc3', 'e5', 'Nf3', 'Nc6', 'g3', 'Bb4', 'Bg2', 'O-O', 'O-O', 'e4']),
    EcoLine('A20', 'English Opening', ['c4', 'e5', 'Nc3', 'Nf6', 'Nf3', 'Nc6', 'g3', 'd5', 'cxd5', 'Nxd5', 'Bg2', 'Nb6']),
    EcoLine('A30', 'English, Symmetrical Variation', ['c4', 'c5', 'Nc3', 'Nc6', 'g3', 'g6', 'Bg2', 'Bg7', 'Nf3', 'Nf6', 'O-O', 'O-O', 'd4', 'cxd4', 'Nxd4']),
    EcoLine('A40', 'Modern Defense (1. d4)', ['d4', 'g6', 'c4', 'Bg7', 'Nc3', 'd6', 'e4', 'e5', 'd5', 'a5']),
    EcoLine('A45', 'Queen\'s Pawn Game', ['d4', 'Nf6', 'Bf4', 'e6', 'e3', 'c5', 'Nf3', 'b6', 'Bd3', 'Bb7']),
    EcoLine('A46', 'Torre Attack', ['d4', 'Nf6', 'Nf3', 'e6', 'Bg5', 'd5', 'e3', 'Be7', 'Bd3', 'O-O', 'Nbd2', 'Nbd7']),
    EcoLine('A50', 'Queen\'s Pawn Game, Black Knights\' Tango', ['d4', 'Nf6', 'c4', 'Nc6', 'Nf3', 'd6', 'Nc3', 'e5', 'd5', 'Nb8']),
    EcoLine('A51', 'Budapest Gambit', ['d4', 'Nf6', 'c4', 'e5', 'dxe5', 'Ng4', 'Bf4', 'Nc6', 'Nf3', 'Bb4+', 'Nbd2', 'Qe7', 'a3', 'Ngxe5', 'Nxe5', 'Nxe5']),
    EcoLine('A53', 'Old Indian Defense', ['d4', 'Nf6', 'c4', 'd6', 'Nc3', 'e5', 'Nf3', 'Nbd7', 'e4', 'Be7', 'Be2', 'O-O']),
    EcoLine('A57', 'Benko Gambit', ['d4', 'Nf6', 'c4', 'c5', 'd5', 'b5', 'cxb5', 'a6', 'bxa6', 'Bxa6', 'Nc3', 'd6', 'Nf3', 'g6']),
    EcoLine('A60', 'Modern Benoni', ['d4', 'Nf6', 'c4', 'c5', 'd5', 'e6', 'Nc3', 'exd5', 'cxd5', 'd6', 'e4', 'g6', 'Nf3', 'Bg7', 'Be2', 'O-O', 'O-O', 'Re8', 'Nd2', 'Na6']),
    EcoLine('A80', 'Dutch Defense', ['d4', 'f5', 'g3', 'Nf6', 'Bg2', 'e6', 'Nf3', 'Be7', 'O-O', 'O-O', 'c4', 'd6', 'Nc3', 'Qe8', 'Re1']),
    EcoLine('A84', 'Dutch Defense', ['d4', 'f5', 'c4', 'Nf6', 'Nc3', 'e6', 'Nf3', 'd5', 'e3', 'c6', 'Bd3', 'Bd6']),
    EcoLine('A90', 'Dutch, Stonewall', ['d4', 'f5', 'c4', 'Nf6', 'g3', 'e6', 'Bg2', 'd5', 'Nf3', 'Bd6', 'O-O', 'O-O', 'b3', 'c6', 'Ba3', 'Bxa3']),

    // ── B: Semi-open games ───────────────────────────────────────────────
    EcoLine('B00', 'Nimzowitsch Defense', ['e4', 'Nc6', 'd4', 'd5', 'Nc3', 'a6', 'Nf3', 'Nf6', 'e5', 'Ne4', 'Bd3', 'Bf5', 'O-O', 'e6', 'Re1', 'Be7']),
    EcoLine('B00', 'Owen Defense', ['e4', 'b6', 'd4', 'Bb7', 'Nc3', 'e6', 'Nf3', 'Bb4', 'Bd3', 'Nf6', 'Qe2', 'O-O', 'O-O', 'd6']),
    EcoLine('B01', 'Scandinavian Defense', ['e4', 'd5', 'exd5', 'Qxd5', 'Nc3', 'Qa5', 'd4', 'Nf6', 'Nf3', 'c6', 'Bc4', 'Bf5', 'Bd2', 'e6', 'Qe2', 'Bb4']),
    EcoLine('B02', 'Alekhine Defense', ['e4', 'Nf6', 'e5', 'Nd5', 'd4', 'd6', 'Nf3', 'dxe5', 'Nxe5', 'c6', 'Be2', 'Bf5', 'O-O', 'Nd7', 'Nf3', 'e6']),
    EcoLine('B06', 'Modern Defense', ['e4', 'g6', 'd4', 'Bg7', 'Nc3', 'd6', 'f4', 'Nf6', 'Nf3', 'O-O', 'Bd3', 'c5', 'd5', 'b5']),
    EcoLine('B07', 'Pirc Defense', ['e4', 'd6', 'd4', 'Nf6', 'Nc3', 'g6', 'Nf3', 'Bg7', 'Be2', 'O-O', 'O-O', 'c6', 'a4', 'Nbd7']),
    EcoLine('B09', 'Pirc, Austrian Attack', ['e4', 'd6', 'd4', 'Nf6', 'Nc3', 'g6', 'f4', 'Bg7', 'Nf3', 'O-O', 'Bd3', 'Na6', 'O-O', 'c5', 'd5', 'Nc7']),
    EcoLine('B10', 'Caro-Kann Defense', ['e4', 'c6', 'd4', 'd5', 'Nc3', 'dxe4', 'Nxe4', 'Bf5', 'Ng3', 'Bg6', 'h4', 'h6', 'Nf3', 'Nd7', 'h5', 'Bh7']),
    EcoLine('B12', 'Caro-Kann, Advance Variation', ['e4', 'c6', 'd4', 'd5', 'e5', 'Bf5', 'Nf3', 'e6', 'Be2', 'c5', 'Be3', 'Nd7', 'O-O', 'Ne7']),
    EcoLine('B13', 'Caro-Kann, Exchange Variation', ['e4', 'c6', 'd4', 'd5', 'exd5', 'cxd5', 'Bd3', 'Nc6', 'c3', 'Nf6', 'Bf4', 'Bg4', 'Qb3', 'Qd7']),
    EcoLine('B14', 'Caro-Kann, Panov-Botvinnik Attack', ['e4', 'c6', 'd4', 'd5', 'exd5', 'cxd5', 'c4', 'Nf6', 'Nc3', 'e6', 'Nf3', 'Bb4', 'cxd5', 'exd5', 'Bd3', 'O-O']),
    EcoLine('B20', 'Sicilian Defense', ['e4', 'c5', 'Nf3', 'e6', 'd4', 'cxd4', 'Nxd4', 'Nf6', 'Nc3', 'd6', 'Be2', 'a6', 'O-O', 'Be7']),
    EcoLine('B21', 'Sicilian, Smith-Morra Gambit', ['e4', 'c5', 'd4', 'cxd4', 'c3', 'dxc3', 'Nxc3', 'Nc6', 'Nf3', 'd6', 'Bc4', 'e6', 'O-O', 'Nf6']),
    EcoLine('B22', 'Sicilian, Alapin Variation', ['e4', 'c5', 'c3', 'd5', 'exd5', 'Qxd5', 'd4', 'Nf6', 'Nf3', 'e6', 'Be2', 'Be7', 'O-O', 'O-O']),
    EcoLine('B23', 'Sicilian, Closed', ['e4', 'c5', 'Nc3', 'Nc6', 'g3', 'g6', 'Bg2', 'Bg7', 'd3', 'd6', 'Be3', 'e6', 'Qd2', 'Nge7']),
    EcoLine('B30', 'Sicilian, Old Sicilian', ['e4', 'c5', 'Nf3', 'Nc6', 'Bc4', 'e6', 'O-O', 'Nf6', 'Re1', 'd6', 'c3', 'Be7']),
    EcoLine('B31', 'Sicilian, Rossolimo Variation', ['e4', 'c5', 'Nf3', 'Nc6', 'Bb5', 'g6', 'Bxc6', 'dxc6', 'd3', 'Bg7', 'h3', 'Nf6', 'Nc3', 'O-O']),
    EcoLine('B33', 'Sicilian, Sveshnikov Variation', ['e4', 'c5', 'Nf3', 'Nc6', 'd4', 'cxd4', 'Nxd4', 'Nf6', 'Nc3', 'e5', 'Ndb5', 'd6', 'Bg5', 'a6', 'Na3', 'b5']),
    EcoLine('B40', 'Sicilian, Taimanov Variation', ['e4', 'c5', 'Nf3', 'e6', 'd4', 'cxd4', 'Nxd4', 'Nc6', 'Nc3', 'Qc7', 'Be3', 'a6', 'Qd2', 'Nf6', 'f3', 'Bb4']),
    EcoLine('B50', 'Sicilian, Classical Variation', ['e4', 'c5', 'Nf3', 'd6', 'd4', 'cxd4', 'Nxd4', 'Nf6', 'Nc3', 'Nc6', 'Bg5', 'e6', 'Qd2', 'a6', 'O-O-O', 'Bd7']),
    EcoLine('B70', 'Sicilian, Dragon Variation', ['e4', 'c5', 'Nf3', 'd6', 'd4', 'cxd4', 'Nxd4', 'Nf6', 'Nc3', 'g6', 'Be3', 'Bg7', 'f3', 'O-O', 'Qd2', 'Nc6', 'Bc4', 'Bd7', 'O-O-O', 'Rc8']),
    EcoLine('B80', 'Sicilian, Scheveningen Variation', ['e4', 'c5', 'Nf3', 'd6', 'd4', 'cxd4', 'Nxd4', 'Nf6', 'Nc3', 'e6', 'g4', 'h6', 'h4', 'Nc6', 'Rg1', 'd5']),
    EcoLine('B90', 'Sicilian, Najdorf Variation', ['e4', 'c5', 'Nf3', 'd6', 'd4', 'cxd4', 'Nxd4', 'Nf6', 'Nc3', 'a6', 'Be3', 'e5', 'Nb3', 'Be6', 'f3', 'Be7', 'Qd2', 'O-O', 'O-O-O', 'Nbd7']),
    EcoLine('B96', 'Sicilian, Najdorf, Poisoned Pawn Variation', ['e4', 'c5', 'Nf3', 'd6', 'd4', 'cxd4', 'Nxd4', 'Nf6', 'Nc3', 'a6', 'Bg5', 'e6', 'f4', 'Qb6', 'Qd2', 'Qxb2', 'Rb1', 'Qa3']),

    // ── C: Open games ────────────────────────────────────────────────────
    EcoLine('C00', 'French Defense', ['e4', 'e6', 'd4', 'd5', 'Nc3', 'Nf6', 'e5', 'Nfd7', 'f4', 'c5', 'Nf3', 'Nc6', 'Be3', 'Qb6']),
    EcoLine('C01', 'French, Exchange Variation', ['e4', 'e6', 'd4', 'd5', 'exd5', 'exd5', 'Bd3', 'Nc6', 'Ne2', 'Bg4', 'c3', 'Bd6', 'O-O', 'Nge7']),
    EcoLine('C02', 'French, Advance Variation', ['e4', 'e6', 'd4', 'd5', 'e5', 'c5', 'c3', 'Nc6', 'Nf3', 'Qb6', 'Bd3', 'cxd4', 'cxd4', 'Bd7']),
    EcoLine('C03', 'French, Tarrasch Variation', ['e4', 'e6', 'd4', 'd5', 'Nd2', 'c5', 'exd5', 'Qxd5', 'Ngf3', 'cxd4', 'Bc4', 'Qd6', 'O-O', 'Nf6']),
    EcoLine('C11', 'French, Classical Variation', ['e4', 'e6', 'd4', 'd5', 'Nc3', 'Nf6', 'e5', 'Nfd7', 'f4', 'c5', 'Nf3', 'Nc6', 'Be3', 'Be7']),
    EcoLine('C15', 'French, Winawer Variation', ['e4', 'e6', 'd4', 'd5', 'Nc3', 'Bb4', 'e5', 'c5', 'a3', 'Bxc3+', 'bxc3', 'Ne7', 'Qg4', 'Qc7', 'Qxg7', 'Rg8']),
    EcoLine('C20', 'King\'s Pawn Game', ['e4', 'e5', 'Nf3', 'Nc6', 'Bc4', 'Bc5', 'c3', 'Nf6', 'd3', 'd6', 'O-O', 'O-O', 'Re1', 'a6', 'Nbd2', 'Be6']),
    EcoLine('C21', 'Center Game', ['e4', 'e5', 'd4', 'exd4', 'Qxd4', 'Nc6', 'Qe3', 'Nf6', 'Nc3', 'Bb4', 'Bd2', 'O-O', 'O-O-O', 'Re8']),
    EcoLine('C23', 'Bishop\'s Opening', ['e4', 'e5', 'Bc4', 'Nf6', 'd3', 'Bc5', 'Nf3', 'd6', 'c3', 'O-O', 'O-O', 'a6', 'Re1', 'Ba7']),
    EcoLine('C25', 'Vienna Game', ['e4', 'e5', 'Nc3', 'Nf6', 'Bc4', 'Nc6', 'd3', 'Bb4', 'Nf3', 'd6', 'O-O', 'O-O']),
    EcoLine('C30', 'King\'s Gambit', ['e4', 'e5', 'f4', 'Bc5', 'Nf3', 'd6', 'c3', 'Nf6', 'd4', 'Bb6', 'fxe5', 'dxe5', 'Nxe5', 'Nxe4']),
    EcoLine('C33', 'King\'s Gambit Accepted', ['e4', 'e5', 'f4', 'exf4', 'Nf3', 'd5', 'exd5', 'Nf6', 'Bc4', 'Nxd5', 'O-O', 'Be7', 'd4', 'O-O']),
    EcoLine('C40', 'King\'s Knight Opening', ['e4', 'e5', 'Nf3', 'd5', 'exd5', 'e4', 'Qe2', 'Qxd5', 'Nc3', 'Qa5', 'Nd4', 'Nf6']),
    EcoLine('C41', 'Philidor Defense', ['e4', 'e5', 'Nf3', 'd6', 'd4', 'Nf6', 'Nc3', 'Nbd7', 'Bc4', 'Be7', 'O-O', 'O-O', 'Re1', 'c6', 'a4', 'Qc7']),
    EcoLine('C42', 'Petrov\'s Defense', ['e4', 'e5', 'Nf3', 'Nf6', 'Nxe5', 'd6', 'Nf3', 'Nxe4', 'd4', 'd5', 'Bd3', 'Be7', 'O-O', 'Nc6', 'Re1', 'Bg4']),
    EcoLine('C44', 'Scotch Game', ['e4', 'e5', 'Nf3', 'Nc6', 'd4', 'exd4', 'Nxd4', 'Bc5', 'Nb3', 'Bb6', 'Nc3', 'Nf6', 'Qe2', 'd6', 'Be3', 'O-O']),
    EcoLine('C45', 'Scotch, Mieses Variation', ['e4', 'e5', 'Nf3', 'Nc6', 'd4', 'exd4', 'Nxd4', 'Nf6', 'Nxc6', 'bxc6', 'e5', 'Qe7', 'Qe2', 'Nd5', 'c4', 'Ba6']),
    EcoLine('C46', 'Three Knights Opening', ['e4', 'e5', 'Nf3', 'Nc6', 'Nc3', 'Nf6', 'Bb5', 'Bb4', 'O-O', 'O-O', 'd3', 'd6', 'Bg5', 'Bxc3', 'bxc3', 'Qe7']),
    EcoLine('C47', 'Four Knights Game', ['e4', 'e5', 'Nf3', 'Nc6', 'Nc3', 'Nf6', 'Bb5', 'Bd6', 'O-O', 'O-O', 'd3', 'h6', 'Ne2', 'Re8', 'Ng3', 'Bf8']),
    EcoLine('C50', 'Italian Game', ['e4', 'e5', 'Nf3', 'Nc6', 'Bc4', 'Bc5', 'c3', 'Nf6', 'd3', 'd6', 'O-O', 'O-O', 'Re1', 'h6', 'Nbd2', 'Be6']),
    EcoLine('C51', 'Evans Gambit', ['e4', 'e5', 'Nf3', 'Nc6', 'Bc4', 'Bc5', 'b4', 'Bxb4', 'c3', 'Ba5', 'd4', 'exd4', 'O-O', 'dxc3', 'Qb3', 'Qf6']),
    EcoLine('C55', 'Two Knights Defense', ['e4', 'e5', 'Nf3', 'Nc6', 'Bc4', 'Nf6', 'Ng5', 'd5', 'exd5', 'Na5', 'Bb5+', 'c6', 'dxc6', 'bxc6', 'Be2', 'h6', 'Nf3', 'e4', 'Ne5', 'Bd6']),
    EcoLine('C60', 'Ruy Lopez', ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'd6', 'd4', 'Bd7', 'Nc3', 'Nf6', 'O-O', 'Be7', 'Re1', 'O-O', 'Bxc6', 'Bxc6']),
    EcoLine('C65', 'Ruy Lopez, Berlin Defense', ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'Nf6', 'O-O', 'Nxe4', 'd4', 'Nd6', 'Bxc6', 'dxc6', 'dxe5', 'Nf5', 'Qxd8+', 'Kxd8']),
    EcoLine('C68', 'Ruy Lopez, Exchange Variation', ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6', 'Bxc6', 'dxc6', 'O-O', 'f6', 'd4', 'exd4', 'Nxd4', 'c5', 'Ne2', 'Qxd1', 'Rxd1', 'Bd7']),
    EcoLine('C70', 'Ruy Lopez, Morphy Defense', ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6', 'Ba4', 'Nf6', 'O-O', 'Be7', 'Re1', 'b5', 'Bb3', 'd6', 'c3', 'O-O', 'h3', 'Na5', 'Bc2', 'c5']),
    EcoLine('C77', 'Ruy Lopez, Anderssen Variation', ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6', 'Ba4', 'Nf6', 'Nc3', 'b5', 'Bb3', 'Be7', 'O-O', 'O-O', 'Re1', 'd6', 'h3', 'Na5']),
    EcoLine('C84', 'Ruy Lopez, Closed', ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6', 'Ba4', 'Nf6', 'O-O', 'Be7', 'Re1', 'b5', 'Bb3', 'd6', 'c3', 'O-O', 'h3', 'Na5', 'Bc2', 'c5', 'd4', 'Qc7']),
    EcoLine('C89', 'Ruy Lopez, Marshall Attack', ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6', 'Ba4', 'Nf6', 'O-O', 'Be7', 'Re1', 'b5', 'Bb3', 'O-O', 'c3', 'd5', 'exd5', 'Nxd5', 'Nxe5', 'Nxe5', 'Rxe5', 'c6']),
    EcoLine('C95', 'Ruy Lopez, Breyer Defense', ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6', 'Ba4', 'Nf6', 'O-O', 'Be7', 'Re1', 'b5', 'Bb3', 'd6', 'c3', 'O-O', 'h3', 'Nb8', 'd4', 'Nbd7']),
    EcoLine('C96', 'Ruy Lopez, Closed, Chigorin Defense', ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6', 'Ba4', 'Nf6', 'O-O', 'Be7', 'Re1', 'b5', 'Bb3', 'd6', 'c3', 'O-O', 'h3', 'Na5', 'Bc2', 'c5', 'd4', 'Qc7', 'Nbd2', 'cxd4', 'cxd4', 'Nc6']),

    // ── D: Closed games ──────────────────────────────────────────────────
    EcoLine('D00', 'Blackmar-Diemer Gambit', ['d4', 'd5', 'e4', 'dxe4', 'Nc3', 'Nf6', 'f3', 'exf3', 'Nxf3', 'g6', 'Bc4', 'Bg7', 'O-O', 'O-O']),
    EcoLine('D02', 'London System', ['d4', 'd5', 'Nf3', 'Nf6', 'Bf4', 'e6', 'e3', 'c5', 'c3', 'Nc6', 'Nbd2', 'Bd6', 'Bg3', 'O-O']),
    EcoLine('D04', 'Colle System', ['d4', 'd5', 'Nf3', 'Nf6', 'e3', 'e6', 'Bd3', 'c5', 'b3', 'Nc6', 'Bb2', 'Bd6', 'O-O', 'O-O', 'Nbd2', 'Qe7']),
    EcoLine('D06', 'Queen\'s Gambit', ['d4', 'd5', 'c4', 'e6', 'Nc3', 'Nf6', 'Bg5', 'Be7', 'e3', 'O-O', 'Nf3', 'h6', 'Bh4', 'b6']),
    EcoLine('D10', 'Slav Defense', ['d4', 'd5', 'c4', 'c6', 'Nf3', 'Nf6', 'Nc3', 'dxc4', 'a4', 'Bf5', 'e3', 'e6', 'Bxc4', 'Bb4', 'O-O', 'O-O']),
    EcoLine('D11', 'Slav, Modern Line', ['d4', 'd5', 'c4', 'c6', 'Nf3', 'Nf6', 'Nc3', 'dxc4', 'a4', 'Bf5', 'e3', 'e6', 'Bxc4', 'Nbd7', 'O-O', 'Bb4']),
    EcoLine('D20', 'Queen\'s Gambit Accepted', ['d4', 'd5', 'c4', 'dxc4', 'Nf3', 'Nf6', 'e3', 'e6', 'Bxc4', 'c5', 'O-O', 'a6', 'dxc5', 'Qxd1', 'Rxd1', 'Bxc5']),
    EcoLine('D30', 'Queen\'s Gambit Declined', ['d4', 'd5', 'c4', 'e6', 'Nf3', 'Nf6', 'Bg5', 'Be7', 'e3', 'O-O', 'Nc3', 'Nbd7', 'Rc1', 'c6', 'Bd3', 'dxc4', 'Bxc4', 'Nd5']),
    EcoLine('D35', 'Queen\'s Gambit Declined, Exchange Variation', ['d4', 'd5', 'c4', 'e6', 'Nc3', 'Nf6', 'cxd5', 'exd5', 'Bg5', 'Be7', 'e3', 'O-O', 'Bd3', 'Nbd7', 'Nf3', 'Re8', 'O-O', 'c6', 'Rc1']),
    EcoLine('D43', 'Semi-Slav Defense', ['d4', 'd5', 'c4', 'e6', 'Nc3', 'Nf6', 'Nf3', 'c6', 'e3', 'Nbd7', 'Bd3', 'dxc4', 'Bxc4', 'b5', 'Bd3', 'Bb7', 'O-O', 'a6', 'e4', 'c5', 'd5']),
    EcoLine('D50', 'Queen\'s Gambit Declined, Orthodox Defense', ['d4', 'd5', 'c4', 'e6', 'Nc3', 'Nf6', 'Bg5', 'Be7', 'e3', 'O-O', 'Nf3', 'Nbd7', 'Rc1', 'c6', 'Bd3', 'dxc4', 'Bxc4', 'Nd5', 'Bxe7', 'Qxe7']),
    EcoLine('D80', 'Grünfeld Defense', ['d4', 'Nf6', 'c4', 'g6', 'Nc3', 'd5', 'Nf3', 'Bg7', 'Qb3', 'dxc4', 'Qxc4', 'O-O', 'e4', 'Bg4', 'Be3', 'Nfd7']),
    EcoLine('D85', 'Grünfeld, Exchange Variation', ['d4', 'Nf6', 'c4', 'g6', 'Nc3', 'd5', 'cxd5', 'Nxd5', 'e4', 'Nxc3', 'bxc3', 'Bg7', 'Nf3', 'c5', 'Rb1', 'O-O']),
    EcoLine('D90', 'Grünfeld, Three Knights Variation', ['d4', 'Nf6', 'c4', 'g6', 'Nc3', 'd5', 'Nf3', 'Bg7', 'Bg5', 'Ne4', 'Bf4', 'Nxc3', 'bxc3', 'dxc4', 'e3', 'c5']),
    EcoLine('D97', 'Grünfeld, Russian Variation', ['d4', 'Nf6', 'c4', 'g6', 'Nc3', 'd5', 'Nf3', 'Bg7', 'Qb3', 'dxc4', 'Qxc4', 'O-O', 'e4', 'Na6', 'Be2', 'c5', 'd5', 'e6']),

    // ── E: Indian defenses ───────────────────────────────────────────────
    EcoLine('E01', 'Catalan Opening', ['d4', 'Nf6', 'c4', 'e6', 'g3', 'd5', 'Bg2', 'Be7', 'Nf3', 'O-O', 'O-O', 'Nbd7', 'Qc2', 'c6', 'Rd1', 'b6']),
    EcoLine('E04', 'Catalan, Open', ['d4', 'Nf6', 'c4', 'e6', 'g3', 'd5', 'Bg2', 'dxc4', 'Nf3', 'a6', 'O-O', 'Nc6', 'e3', 'Rb8', 'Qe2', 'b5']),
    EcoLine('E11', 'Bogo-Indian Defense', ['d4', 'Nf6', 'c4', 'e6', 'Nf3', 'Bb4+', 'Bd2', 'Qe7', 'g3', 'O-O', 'Bg2', 'd5', 'O-O', 'Nbd7']),
    EcoLine('E12', 'Queen\'s Indian Defense', ['d4', 'Nf6', 'c4', 'e6', 'Nf3', 'b6', 'g3', 'Bb7', 'Bg2', 'Be7', 'O-O', 'O-O', 'Nc3', 'Ne4', 'Qc2', 'Nxc3', 'Qxc3', 'c5']),
    EcoLine('E20', 'Nimzo-Indian Defense', ['d4', 'Nf6', 'c4', 'e6', 'Nc3', 'Bb4', 'e3', 'O-O', 'Bd3', 'd5', 'Nf3', 'c5', 'O-O', 'Nc6', 'a3', 'Bxc3', 'bxc3', 'dxc4']),
    EcoLine('E21', 'Nimzo-Indian, Three Knights Variation', ['d4', 'Nf6', 'c4', 'e6', 'Nc3', 'Bb4', 'Nf3', 'O-O', 'Bg5', 'd5', 'e3', 'Nbd7', 'Rc1', 'c5', 'cxd5', 'exd5']),
    EcoLine('E32', 'Nimzo-Indian, Classical Variation', ['d4', 'Nf6', 'c4', 'e6', 'Nc3', 'Bb4', 'Qc2', 'O-O', 'a3', 'Bxc3+', 'Qxc3', 'b6', 'Bg5', 'Bb7', 'f3', 'h6']),
    EcoLine('E60', 'King\'s Indian Defense', ['d4', 'Nf6', 'c4', 'g6', 'Nf3', 'Bg7', 'g3', 'O-O', 'Bg2', 'd6', 'O-O', 'Nbd7', 'Nc3', 'e5', 'e4', 'c6']),
    EcoLine('E73', 'King\'s Indian, Classical Variation', ['d4', 'Nf6', 'c4', 'g6', 'Nc3', 'Bg7', 'e4', 'd6', 'Be2', 'O-O', 'Bg5', 'c5', 'd5', 'e6', 'Nf3', 'exd5', 'cxd5', 'a6']),
    EcoLine('E76', 'King\'s Indian, Four Pawns Attack', ['d4', 'Nf6', 'c4', 'g6', 'Nc3', 'Bg7', 'e4', 'd6', 'f4', 'O-O', 'Nf3', 'c5', 'd5', 'e6', 'Be2', 'exd5', 'cxd5']),
    EcoLine('E80', 'King\'s Indian, Sämisch Variation', ['d4', 'Nf6', 'c4', 'g6', 'Nc3', 'Bg7', 'e4', 'd6', 'f3', 'O-O', 'Be3', 'e5', 'd5', 'c6', 'Qd2', 'cxd5', 'cxd5', 'a6', 'Nge2', 'Nbd7']),
    EcoLine('E92', 'King\'s Indian, Classical Main Line', ['d4', 'Nf6', 'c4', 'g6', 'Nc3', 'Bg7', 'e4', 'd6', 'Nf3', 'O-O', 'Be2', 'e5', 'O-O', 'Nc6', 'd5', 'Ne7', 'b4', 'Nh5', 'Re1', 'f5']),
    EcoLine('E97', 'King\'s Indian, Mar del Plata Variation', ['d4', 'Nf6', 'c4', 'g6', 'Nc3', 'Bg7', 'e4', 'd6', 'Nf3', 'O-O', 'Be2', 'e5', 'O-O', 'Nc6', 'd5', 'Ne7', 'Ne1', 'Nd7', 'Be3', 'f5']),
  ];
}
