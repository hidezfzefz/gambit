import 'package:flutter_test/flutter_test.dart';
import 'package:gambit/core/errors.dart';
import 'package:gambit/core/utils/fen_validator.dart';

void main() {
  group('FenValidator.check valid positions', () {
    test('accepts and normalizes the initial position', () {
      final check = FenValidator.check('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1');
      expect(check.isValid, isTrue);
      expect(check.errorCode, isNull);
      expect(check.normalized, 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1');
      expect(check.position!.turn.name, 'white');
    });

    test('fills in missing halfmove and fullmove counters', () {
      final check = FenValidator.check('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -');
      expect(check.isValid, isTrue);
      expect(check.normalized!.split(' ').length, 6);
      expect(check.normalized, endsWith(' 0 1'));
    });

    test('normalizes extra whitespace', () {
      final check = FenValidator.check('  8/8/8/4k3/8/8/8/4K3   w   -   -   0   1  ');
      expect(check.isValid, isTrue);
      expect(check.normalized, '8/8/8/4k3/8/8/8/4K3 w - - 0 1');
    });

    test('accepts a legal en passant square after a double push', () {
      final check = FenValidator.check('rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1');
      expect(check.isValid, isTrue);
      expect(check.position!.epSquare!.name, 'e3');
    });

    test('accepts positions without castling rights', () {
      final check = FenValidator.check('4k3/8/8/8/8/8/8/4K3 w - - 0 1');
      expect(check.isValid, isTrue);
    });
  });

  group('FenValidator.check rejects malformed input', () {
    test('empty input', () {
      final check = FenValidator.check('   ');
      expect(check.isValid, isFalse);
      expect(check.errorCode, 'empty');
    });

    test('newlines / injection attempts', () {
      expect(FenValidator.check('8/8/8/4k3/8/8/8/4K3 w - - 0 1\ngo depth 20').errorCode, 'format');
      expect(FenValidator.check('8/8/8/4k3/8/8/8/4K3 w - - 0 1\r\nquit').errorCode, 'format');
      expect(FenValidator.check('8/8/8/4k3/8/8/8/4K3 w - - 0 1\u0000').errorCode, 'format');
    });

    test('too long', () {
      final check = FenValidator.check('8/8/8/4k3/8/8/8/4K3 w - - 0 1 ${'x' * 200}');
      expect(check.isValid, isFalse);
      expect(check.errorCode, 'too_long');
    });

    test('too few or too many fields', () {
      expect(FenValidator.check('8/8/8/4k3/8/8/8/4K3 w -').errorCode, 'field_count');
      expect(FenValidator.check('8/8/8/4k3/8/8/8/4K3 w - - 0 1 extra').errorCode, 'field_count');
    });

    test('board shape and characters', () {
      expect(FenValidator.check('8/8/8/4k3/8/8/8/4K3X w - - 0 1').errorCode, 'board_chars');
      expect(FenValidator.check('8/8/8/4k3/8/8/8/4K3/8 w - - 0 1').errorCode, 'board_ranks');
      expect(FenValidator.check('8/8/8/4k3/8/8/8/4K3X w - - 0 1').isValid, isFalse);
    });

    test('side to move', () {
      expect(FenValidator.check('8/8/8/4k3/8/8/8/4K3 x - - 0 1').errorCode, 'turn');
    });

    test('castling characters and rights consistency', () {
      expect(FenValidator.check('8/8/8/4k3/8/8/8/4K3 w X - 0 1').errorCode, 'castling');
      // White keeps K but the rook on h1 is gone.
      final noRook = FenValidator.check('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBN1 w KQkq - 0 1');
      expect(noRook.isValid, isFalse);
      expect(noRook.errorCode, 'castling_rights');
      // White keeps K but the king is no longer on e1 (it has moved to f1).
      final movedKing = FenValidator.check('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQ1KNR w KQkq - 0 1');
      expect(movedKing.isValid, isFalse);
      expect(movedKing.errorCode, 'castling_rights');
    });

    test('en passant square needs a matching double push', () {
      final bad = FenValidator.check('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq e6 0 1');
      expect(bad.isValid, isFalse);
      expect(bad.errorCode, 'en_passant');
      final wrongSide = FenValidator.check('rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR w KQkq e3 0 1');
      expect(wrongSide.isValid, isFalse);
      expect(wrongSide.errorCode, 'en_passant');
    });

    test('counters', () {
      expect(FenValidator.check('8/8/8/4k3/8/8/8/4K3 w - - x 1').errorCode, 'counters');
      expect(FenValidator.check('8/8/8/4k3/8/8/8/4K3 w - - 0 x').errorCode, 'counters');
      expect(FenValidator.check('8/8/8/4k3/8/8/8/4K3 w - - 0 0').errorCode, 'fullmove');
      expect(FenValidator.check('8/8/8/4k3/8/8/8/4K3 w - - 201 1').errorCode, 'halfmove');
    });

    test('king counts and material sanity', () {
      expect(FenValidator.check('8/8/8/4k3/8/8/8/8 w - - 0 1').errorCode, 'kings');
      expect(FenValidator.check('8/8/8/4k3/8/8/8/3KK3 w - - 0 1').errorCode, 'kings');
      // Pawns on the first rank.
      expect(FenValidator.check('4k3/8/8/8/8/8/8/P3K3 w - - 0 1').errorCode, 'pawn_backrank');
      // Nine white pawns.
      expect(
        FenValidator.check('4k3/8/8/8/PPPPPPPP/PPPPPPPP/8/4K3 w - - 0 1').errorCode,
        anyOf('pawn_backrank', 'piece_count'),
      );
    });

    test('crazyhouse pockets are rejected', () {
      final check = FenValidator.check('4k3/8/8/8/8/8/8/4K3[Qq] w - - 0 1');
      expect(check.isValid, isFalse);
      expect(check.errorCode, 'variant');
    });

    test('the side that just moved cannot still be in check', () {
      final check = FenValidator.check('4k3/8/8/8/8/8/4R3/4K3 w - - 0 1');
      expect(check.isValid, isFalse);
      expect(check.errorCode, 'illegal_oppositeCheck');
    });

    test('both kings in check / impossible check', () {
      final check = FenValidator.check('4k3/4R3/8/8/8/8/4r3/4K3 w - - 0 1');
      expect(check.isValid, isFalse);
    });
  });

  group('FenCheck helpers', () {
    test('requirePosition returns the parsed position for valid input', () {
      final check = FenValidator.check('8/8/8/4k3/8/8/8/4K3 w - - 0 1');
      expect(check.requirePosition('ignored').fen, '8/8/8/4k3/8/8/8/4K3 w - - 0 1');
    });

    test('requirePosition throws InvalidFenException for invalid input', () {
      final check = FenValidator.check('nonsense');
      expect(() => check.requirePosition('nonsense'), throwsA(isA<InvalidFenException>()));
    });

    test('normalize returns canonical FEN or throws', () {
      expect(FenValidator.normalize('8/8/8/4k3/8/8/8/4K3 w - -'), '8/8/8/4k3/8/8/8/4K3 w - - 0 1');
      expect(() => FenValidator.normalize('bad'), throwsA(isA<InvalidFenException>()));
    });

    test('isValid convenience', () {
      expect(FenValidator.isValid('8/8/8/4k3/8/8/8/4K3 w - - 0 1'), isTrue);
      expect(FenValidator.isValid(''), isFalse);
    });

    test('toString summarises validity', () {
      final valid = FenValidator.check('8/8/8/4k3/8/8/8/4K3 w - - 0 1');
      expect(valid.toString(), startsWith('FenCheck(valid:'));
      expect(valid.toString(), contains('8/8/8/4k3/8/8/8/4K3 w - - 0 1'));
      final invalid = FenValidator.check('');
      expect(invalid.toString(), contains('empty'));
    });
  });
}
