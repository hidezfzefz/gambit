import 'dart:async';
import 'dart:convert';

import 'package:dartchess/dartchess.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/utils/fen_validator.dart';
import '../../data/import/online_import.dart';
import '../../data/import/pgn_codec.dart';
import '../../domain/chess/chess_game.dart';
import '../../providers/providers.dart';
import '../board/board_view.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'play_setup_screen.dart';

/// Import games from PGN text/files, Lichess/Chess.com usernames, or build a
/// custom position with the FEN editor.
class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key});

  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  // PGN tab
  final TextEditingController _pgn = TextEditingController();
  bool _pgnBusy = false;
  String? _pgnError;
  List<ChessGame> _pgnPreview = const [];
  List<String> _pgnWarnings = const [];
  bool _pgnImported = false;

  // Online tab
  late final TextEditingController _lichess;
  late final TextEditingController _chesscom;
  String? _onlineBusy; // 'lichess' | 'chesscom'
  String? _onlineError;
  List<ChessGame> _onlinePreview = const [];
  String? _onlineImportedSource;

  // FEN tab
  final TextEditingController _fen = TextEditingController(text: Chess.initial.fen);
  bool _editorOpen = false;
  Board _editBoard = Board.empty;
  Side _editTurn = Side.white;
  final Set<String> _editCastling = <String>{};
  Piece? _palette = const Piece(color: Side.white, role: Role.queen);
  String? _fenMessage;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    final settings = ref.read(settingsProvider);
    _lichess = TextEditingController(text: settings.lichessUsername);
    _chesscom = TextEditingController(text: settings.chesscomUsername);
    _fen.addListener(_onFenTextChanged);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _pgn.dispose();
    _lichess.dispose();
    _chesscom.dispose();
    _fen.removeListener(_onFenTextChanged);
    _fen.dispose();
    super.dispose();
  }

  // ── PGN ────────────────────────────────────────────────────────────────

  void _parsePgnPreview() {
    final text = _pgn.text.trim();
    if (text.isEmpty) {
      setState(() {
        _pgnError = 'Paste a PGN or choose a .pgn file first.';
        _pgnPreview = const [];
        _pgnWarnings = const [];
        _pgnImported = false;
      });
      return;
    }
    final result = PgnCodec.parseMany(text, source: 'pgn', pgnSource: 'paste');
    setState(() {
      _pgnError = result.games.isEmpty ? (result.errors.isNotEmpty ? result.errors.first : 'No games found in that PGN.') : null;
      _pgnPreview = result.games;
      _pgnWarnings = result.errors;
      _pgnImported = false;
    });
  }

  Future<void> _pickPgnFile() async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Choose a PGN file',
        type: FileType.custom,
        allowedExtensions: ['pgn', 'txt'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final text = _decodeBytes(bytes);
      if (text.trim().isEmpty) {
        setState(() => _pgnError = 'That file could not be read as text.');
        return;
      }
      _pgn.text = text;
      _parsePgnPreview();
    } catch (e) {
      if (mounted) {
        setState(() => _pgnError = 'Could not open the file: $e');
      }
    }
  }

  String _decodeBytes(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return latin1.decode(bytes, allowInvalid: true);
    }
  }

  Future<void> _importPgn() async {
    if (_pgnBusy) return;
    if (_pgnPreview.isEmpty) {
      _parsePgnPreview();
      return;
    }
    setState(() => _pgnBusy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final count = await ref.read(gamesProvider.notifier).importGames(_pgnPreview);
      if (!mounted) return;
      setState(() {
        _pgnBusy = false;
        _pgnImported = true;
      });
      messenger.showSnackBar(SnackBar(content: Text('Imported $count game${count == 1 ? '' : 's'} into your library.')));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pgnBusy = false;
        _pgnError = 'Could not save the games: $e';
      });
    }
  }

  // ── Online ─────────────────────────────────────────────────────────────

  Future<void> _importOnline(String source) async {
    if (_onlineBusy != null) return;
    final username = (source == 'lichess' ? _lichess : _chesscom).text.trim();
    final validation = OnlineImportService.validateUsername(username);
    if (validation != null) {
      setState(() {
        _onlineError = validation;
        _onlinePreview = const [];
        _onlineImportedSource = null;
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _onlineBusy = source;
      _onlineError = null;
      _onlinePreview = const [];
      _onlineImportedSource = null;
    });
    final service = OnlineImportService();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final games = source == 'lichess'
          ? await service.importLichess(username, maxGames: 12)
          : await service.importChesscom(username, maxGames: 12);
      if (!mounted) return;
      await ref.read(settingsProvider.notifier).update(
            (s) => source == 'lichess' ? s.copyWith(lichessUsername: username) : s.copyWith(chesscomUsername: username),
          );
      final count = await ref.read(gamesProvider.notifier).importGames(games);
      if (!mounted) return;
      setState(() {
        _onlineBusy = null;
        _onlinePreview = games;
        _onlineImportedSource = source;
        _onlineError = null;
      });
      messenger.showSnackBar(SnackBar(content: Text('Imported $count recent game${count == 1 ? '' : 's'} from ${source == 'lichess' ? 'Lichess' : 'Chess.com'}.')));
    } on ImportException catch (e) {
      if (mounted) {
        setState(() {
          _onlineBusy = null;
          _onlineError = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _onlineBusy = null;
          _onlineError = 'Import failed: $e';
        });
      }
    } finally {
      service.dispose();
    }
  }

  // ── FEN editor ─────────────────────────────────────────────────────────

  void _onFenTextChanged() {
    if (_editorOpen) return;
    if (mounted) setState(() => _fenMessage = null);
  }

  String _fenFromEdits() {
    final buffer = StringBuffer();
    for (var rank = 7; rank >= 0; rank--) {
      var empty = 0;
      for (var file = 0; file < 8; file++) {
        final piece = _editBoard.pieceAt(Square(rank * 8 + file));
        if (piece == null) {
          empty++;
        } else {
          if (empty > 0) {
            buffer.write(empty);
            empty = 0;
          }
          final letter = switch (piece.role) {
            Role.king => 'k',
            Role.queen => 'q',
            Role.rook => 'r',
            Role.bishop => 'b',
            Role.knight => 'n',
            Role.pawn => 'p',
          };
          buffer.write(piece.color == Side.white ? letter.toUpperCase() : letter);
        }
      }
      if (empty > 0) buffer.write(empty);
      if (rank > 0) buffer.write('/');
    }
    final castle = ['K', 'Q', 'k', 'q'].where(_editCastling.contains).join();
    final halfmove = _currentFenParts.length > 4 ? _currentFenParts[4] : '0';
    final fullmove = _currentFenParts.length > 5 ? _currentFenParts[5] : '1';
    return '$buffer ${_editTurn == Side.white ? 'w' : 'b'} ${castle.isEmpty ? '-' : castle} - $halfmove $fullmove';
  }

  List<String> get _currentFenParts => _fen.text.trim().split(RegExp(r'\s+'));

  SquareSet _castlingRightsFor(Set<String> castling) {
    var rights = SquareSet.empty;
    if (castling.contains('K')) rights = rights.withSquare(Square.h1);
    if (castling.contains('Q')) rights = rights.withSquare(Square.a1);
    if (castling.contains('k')) rights = rights.withSquare(Square.h8);
    if (castling.contains('q')) rights = rights.withSquare(Square.a8);
    return rights;
  }

  /// Best-effort Position for the board editor preview. When the board is
  /// still incomplete (for example while placing kings) this returns the
  /// initial position; the editor passes `boardOverride: _editBoard` so the
  /// raw edited pieces are still what gets drawn.
  Position _editPosition() {
    try {
      return Position.setupPosition(
        Rule.chess,
        Setup(
          board: _editBoard,
          turn: _editTurn,
          castlingRights: _castlingRightsFor(_editCastling),
          halfmoves: 0,
          fullmoves: 1,
        ),
        ignoreImpossibleCheck: true,
      );
    } catch (_) {
      return Chess.initial;
    }
  }

  void _openEditor() {
    final check = FenValidator.check(_fen.text);
    if (!check.isValid) {
      setState(() => _fenMessage = check.errorMessage ?? 'Fix the FEN before opening the board editor.');
      return;
    }
    final position = check.position!;
    final parts = position.fen.split(' ');
    final castle = parts.length > 2 ? parts[2] : '-';
    setState(() {
      _editorOpen = true;
      _editBoard = position.board;
      _editTurn = position.turn;
      _editCastling
        ..clear()
        ..addAll(castle.split('').where((c) => 'KQkq'.contains(c)));
      _palette = const Piece(color: Side.white, role: Role.queen);
      _fen.text = position.fen;
      _fenMessage = null;
    });
  }

  void _closeEditor() {
    final text = _fenFromEdits();
    setState(() {
      _editorOpen = false;
      _fen.text = text;
      _fenMessage = null;
    });
  }

  void _resetEditor() {
    final pos = Chess.initial;
    setState(() {
      _editBoard = pos.board;
      _editTurn = Side.white;
      _editCastling
        ..clear()
        ..addAll(['K', 'Q', 'k', 'q']);
      _palette = const Piece(color: Side.white, role: Role.queen);
      _fen.text = pos.fen;
      _fenMessage = null;
    });
  }

  void _clearEditor() {
    setState(() {
      _editBoard = Board.empty;
      _editTurn = Side.white;
      _editCastling.clear();
      _fen.text = _fenFromEdits();
      _fenMessage = null;
    });
  }

  void _editSquare(Square square) {
    final palette = _palette;
    var board = _editBoard;
    if (palette == null) {
      board = board.removePieceAt(square);
    } else {
      if (palette.role == Role.king) {
        // Only one king per side: move an existing king instead of duplicating.
        final existing = board.piecesOf(palette.color, Role.king).squares;
        for (final sq in existing) {
          if (sq != square) board = board.removePieceAt(sq);
        }
      }
      board = board.setPieceAt(square, palette);
    }
    final next = _fenFromEditsWith(board, _editTurn, _editCastling);
    setState(() {
      _editBoard = board;
      _fen.text = next;
      _fenMessage = null;
    });
  }

  String _fenFromEditsWith(Board board, Side turn, Set<String> castling) {
    final savedBoard = _editBoard;
    final savedTurn = _editTurn;
    final savedCastling = {..._editCastling};
    _editBoard = board;
    _editTurn = turn;
    _editCastling
      ..clear()
      ..addAll(castling);
    final result = _fenFromEdits();
    _editBoard = savedBoard;
    _editTurn = savedTurn;
    _editCastling
      ..clear()
      ..addAll(savedCastling);
    return result;
  }

  void _playFromFen() {
    final text = _editorOpen ? _fenFromEdits() : _fen.text;
    final check = FenValidator.check(text);
    if (!check.isValid) {
      setState(() => _fenMessage = check.errorMessage ?? 'Invalid FEN.');
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => PlaySetupScreen(initialFen: check.normalized)));
  }

  Future<void> _copyFen() async {
    final text = _editorOpen ? _fenFromEdits() : _fen.text.trim();
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('FEN copied to clipboard.')));
    }
  }

  // ── Build ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Import'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [
            Tab(icon: Icon(Icons.description_outlined), text: 'PGN'),
            Tab(icon: Icon(Icons.public_rounded), text: 'Online'),
            Tab(icon: Icon(Icons.grid_on_rounded), text: 'FEN editor'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _buildPgnTab(theme),
          _buildOnlineTab(theme),
          _buildFenTab(theme),
        ],
      ),
    );
  }

  Widget _buildPgnTab(ThemeData theme) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(Insets.page, 12, Insets.page, 32),
      children: [
        Text(
          'Paste one or more PGN games, or open a .pgn file from your device. Everything is validated move by move before it enters your library.',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pgnBusy ? null : _pickPgnFile,
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: const Text('Choose .pgn file'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pgnBusy
                    ? null
                    : () {
                        _pgn.clear();
                        setState(() {
                          _pgnError = null;
                          _pgnPreview = const [];
                          _pgnWarnings = const [];
                          _pgnImported = false;
                        });
                      },
                icon: const Icon(Icons.backspace_outlined, size: 18),
                label: const Text('Clear'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _pgn,
          enabled: !_pgnBusy,
          minLines: 8,
          maxLines: 14,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.35),
          decoration: const InputDecoration(
            hintText: '[Event "..."]\n1. e4 e5 2. Nf3 Nc6 ...',
            alignLabelWithHint: true,
          ),
        ),
        if (_pgnError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_pgnError!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error, fontWeight: FontWeight.w700)),
          ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pgnBusy ? null : _parsePgnPreview,
                icon: const Icon(Icons.fact_check_outlined, size: 18),
                label: const Text('Validate'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: _pgnBusy || _pgnPreview.isEmpty ? null : _importPgn,
                icon: _pgnBusy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.download_rounded, size: 18),
                label: Text(_pgnBusy ? 'Importing…' : 'Import ${_pgnPreview.isEmpty ? '' : '${_pgnPreview.length} '}game${_pgnPreview.length == 1 ? '' : 's'}'),
              ),
            ),
          ],
        ),
        if (_pgnWarnings.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: AppCard(
              borderColor: const Color(0xFFD9891A).withValues(alpha: 0.5),
              color: const Color(0xFFD9891A).withValues(alpha: 0.07),
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${_pgnWarnings.length} entr${_pgnWarnings.length == 1 ? 'y was' : 'ies were'} skipped', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  ..._pgnWarnings.take(5).map((w) => Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text('• $w', style: theme.textTheme.bodySmall),
                      )),
                ],
              ),
            ),
          ),
        if (_pgnPreview.isNotEmpty) ...[
          const SizedBox(height: 14),
          SectionHeader('Ready to import', subtitle: '${_pgnPreview.length} valid game${_pgnPreview.length == 1 ? '' : 's'}'),
          ..._pgnPreview.take(50).map((g) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _ImportedGameTile(game: g),
              )),
          if (_pgnPreview.length > 50)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('…and ${_pgnPreview.length - 50} more.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ),
        ],
        if (_pgnImported) ...[
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.library_books_rounded, size: 18),
            label: const Text('Done — imported games are in Review'),
          ),
        ],
      ],
    );
  }

  Widget _buildOnlineTab(ThemeData theme) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(Insets.page, 12, Insets.page, 32),
      children: [
        Text(
          'Fetch your recent public games. Online import only runs when you tap Import; the rest of Gambit works completely offline and no account is needed.',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
        ),
        const SizedBox(height: 12),
        _onlineCard(
          theme,
          source: 'lichess',
          title: 'Lichess',
          subtitle: 'Up to 12 most recent public games, including clocks and opening tags.',
          icon: Icons.public_rounded,
          color: const Color(0xFF2E7D5B),
          controller: _lichess,
        ),
        const SizedBox(height: 12),
        _onlineCard(
          theme,
          source: 'chesscom',
          title: 'Chess.com',
          subtitle: 'Walks your public monthly archives and imports up to 12 recent games.',
          icon: Icons.public_rounded,
          color: const Color(0xFF2F6FD8),
          controller: _chesscom,
        ),
        if (_onlineError != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: AppCard(
              borderColor: theme.colorScheme.error.withValues(alpha: 0.5),
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline_rounded, color: theme.colorScheme.error, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_onlineError!, style: theme.textTheme.bodySmall)),
                ],
              ),
            ),
          ),
        if (_onlinePreview.isNotEmpty) ...[
          const SizedBox(height: 16),
          SectionHeader(
            '${_onlineImportedSource == 'lichess' ? 'Lichess' : 'Chess.com'} games imported',
            subtitle: '${_onlinePreview.length} game${_onlinePreview.length == 1 ? '' : 's'} added to your library',
          ),
          ..._onlinePreview.take(12).map((g) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _ImportedGameTile(game: g),
              )),
          const SizedBox(height: 4),
          FilledButton.tonalIcon(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.library_books_rounded, size: 18),
            label: const Text('Done — imported games are in Review'),
          ),
        ],
      ],
    );
  }

  Widget _onlineCard(
    ThemeData theme, {
    required String source,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required TextEditingController controller,
  }) {
    final busy = _onlineBusy == source;
    final disabled = _onlineBusy != null && !busy;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                    Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.3)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            enabled: _onlineBusy == null,
            textInputAction: TextInputAction.search,
            autocorrect: false,
            onSubmitted: (_) => _importOnline(source),
            decoration: InputDecoration(
              labelText: '$title username',
              prefixIcon: const Icon(Icons.alternate_email_rounded),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: disabled ? null : () => _importOnline(source),
              icon: busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.cloud_download_outlined, size: 18),
              label: Text(busy ? 'Fetching games…' : 'Import from $title'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFenTab(ThemeData theme) {
    final settings = ref.watch(settingsProvider);
    final boardTheme = BoardTheme.byId(settings.boardThemeId);
    final pieceSet = PieceSetStyle.byId(settings.pieceSetId);
    final fenText = _fen.text.trim();
    final check = _editorOpen ? FenValidator.check(_fenFromEdits()) : FenValidator.check(fenText);
    final previewPosition = _editorOpen ? _editPosition() : check.position;

    return ListView(
      padding: const EdgeInsets.fromLTRB(Insets.page, 12, Insets.page, 32),
      children: [
        Text(
          'Paste a FEN to jump into a position, or edit pieces directly on the board. Every position is validated before it can be played.',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _fen,
          readOnly: _editorOpen,
          maxLines: 3,
          minLines: 2,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.35),
          decoration: InputDecoration(
            labelText: _editorOpen ? 'FEN (generated by the board editor)' : 'FEN',
            suffixIcon: IconButton(
              tooltip: 'Paste from clipboard',
              onPressed: _editorOpen
                  ? null
                  : () async {
                      final data = await Clipboard.getData(Clipboard.kTextPlain);
                      if (data?.text != null && mounted) {
                        setState(() {
                          _fen.text = data!.text!.trim();
                          _fenMessage = null;
                        });
                      }
                    },
              icon: const Icon(Icons.content_paste_rounded),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Icon(
              check.isValid ? Icons.check_circle_rounded : Icons.error_outline_rounded,
              size: 18,
              color: check.isValid ? const Color(0xFF2E8B57) : theme.colorScheme.error,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _fenMessage ?? (check.isValid ? 'Valid position · ${_sideToMoveLabel(check.position!)} to move' : (check.errorMessage ?? 'Invalid FEN')),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: check.isValid && _fenMessage == null ? const Color(0xFF2E8B57) : theme.colorScheme.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        if (previewPosition != null) ...[
          const SizedBox(height: 10),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AspectRatio(
                aspectRatio: 1,
                child: BoardView(
                  position: previewPosition,
                  boardOverride: _editorOpen ? _editBoard : null,
                  flipped: (_editorOpen ? _editTurn : previewPosition.turn) == Side.black && !_editorOpen,
                  theme: boardTheme,
                  pieceSet: pieceSet,
                  showCoordinates: true,
                  interactive: _editorOpen,
                  onSquareTap: _editorOpen ? _editSquare : null,
                  semanticLabel: _editorOpen ? 'FEN board editor' : 'FEN preview board',
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (_editorOpen) ...[
          const SectionHeader('Palette', subtitle: 'Pick a piece, then tap a square. The eraser removes pieces.'),
          AppCard(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _PaletteChip(
                      selected: _palette == null,
                      onTap: () => setState(() => _palette = null),
                      child: const Icon(Icons.backspace_outlined, size: 20),
                    ),
                    ..._palettePieces.map((p) => _PaletteChip(
                          selected: _palette == p,
                          onTap: () => setState(() => _palette = p),
                          child: Text(
                            pieceGlyph(p.role),
                            style: TextStyle(
                              fontFamily: 'GambitPieces',
                              fontSize: 26,
                              height: 1.0,
                              color: p.color == Side.white ? const Color(0xFFFAF7EF) : const Color(0xFF27221E),
                              shadows: [
                                Shadow(color: p.color == Side.white ? const Color(0xFF2A241E) : const Color(0xFFE9E1D4), blurRadius: 2),
                              ],
                            ),
                          ),
                        )),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text('Side to move', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SegmentedButton<Side>(
                        segments: const [
                          ButtonSegment(value: Side.white, label: Text('White'), icon: Icon(Icons.circle, color: Colors.white)),
                          ButtonSegment(value: Side.black, label: Text('Black'), icon: Icon(Icons.circle, color: Colors.black)),
                        ],
                        selected: {_editTurn},
                        onSelectionChanged: (s) => setState(() {
                          _editTurn = s.first;
                          _fen.text = _fenFromEdits();
                          _fenMessage = null;
                        }),
                        showSelectedIcon: false,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text('Castling rights', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final entry in const {
                      'K': 'White kingside',
                      'Q': 'White queenside',
                      'k': 'Black kingside',
                      'q': 'Black queenside',
                    }.entries)
                      FilterChip(
                        label: Text(entry.value),
                        selected: _editCastling.contains(entry.key),
                        onSelected: (selected) {
                          setState(() {
                            if (selected) {
                              _editCastling.add(entry.key);
                            } else {
                              _editCastling.remove(entry.key);
                            }
                            _fen.text = _fenFromEditsWith(_editBoard, _editTurn, _editCastling);
                            _fenMessage = null;
                          });
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: OutlinedButton.icon(onPressed: _resetEditor, icon: const Icon(Icons.restart_alt_rounded, size: 18), label: const Text('Starting position'))),
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton.icon(onPressed: _clearEditor, icon: const Icon(Icons.clear_all_rounded, size: 18), label: const Text('Clear board'))),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _closeEditor,
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: const Text('Finish editing'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: check.isValid ? _playFromFen : null,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('Play this position'),
                ),
              ),
            ],
          ),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: check.isValid ? _openEditor : null,
                  icon: const Icon(Icons.edit_rounded, size: 18),
                  label: const Text('Edit on board'),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                tooltip: 'Copy FEN',
                onPressed: fenText.isEmpty ? null : _copyFen,
                icon: const Icon(Icons.copy_rounded, size: 18),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: check.isValid ? _playFromFen : null,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('Play from FEN'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Try a sample', style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: const [
                    _FenSample(label: 'Starting position', fen: 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1'),
                    _FenSample(label: 'Italian game', fen: 'r1bqk1nr/pppp1ppp/2n5/2b1p3/2B1P3/5N2/PPPP1PPP/RNBQK2R w KQkq - 4 4'),
                    _FenSample(label: 'Lucena', fen: '3K4/3P4/3k4/8/8/8/1r6/4R3 w - - 0 1'),
                    _FenSample(label: 'Mate in one', fen: '6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1'),
                  ].map((s) => ActionChip(
                        label: Text(s.label),
                        onPressed: () => setState(() {
                          _fen.text = s.fen;
                          _fenMessage = null;
                        }),
                      )).toList(),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  static const List<Piece> _palettePieces = [
    Piece(color: Side.white, role: Role.king),
    Piece(color: Side.white, role: Role.queen),
    Piece(color: Side.white, role: Role.rook),
    Piece(color: Side.white, role: Role.bishop),
    Piece(color: Side.white, role: Role.knight),
    Piece(color: Side.white, role: Role.pawn),
    Piece(color: Side.black, role: Role.king),
    Piece(color: Side.black, role: Role.queen),
    Piece(color: Side.black, role: Role.rook),
    Piece(color: Side.black, role: Role.bishop),
    Piece(color: Side.black, role: Role.knight),
    Piece(color: Side.black, role: Role.pawn),
  ];

  String _sideToMoveLabel(Position position) => position.turn == Side.white ? 'White' : 'Black';
}

class _PaletteChip extends StatelessWidget {
  const _PaletteChip({required this.selected, required this.onTap, required this.child});

  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? theme.colorScheme.primaryContainer : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? theme.colorScheme.primary : theme.colorScheme.outlineVariant, width: selected ? 2 : 1),
        ),
        child: child,
      ),
    );
  }
}

class _FenSample {
  const _FenSample({required this.label, required this.fen});
  final String label;
  final String fen;
}

class _ImportedGameTile extends StatelessWidget {
  const _ImportedGameTile({required this.game});

  final ChessGame game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: theme.colorScheme.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
            child: Text(
              game.resultPgn == '*' ? '…' : game.resultPgn,
              style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w900, color: theme.colorScheme.primary),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${game.white} vs ${game.black}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (game.openingName != null) '${game.openingCode ?? ''} ${game.openingName}'.trim(),
                    '${game.moves.length} plies',
                    if (game.timeControl != null && !game.timeControl!.isUnlimited) game.timeControl!.label,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
