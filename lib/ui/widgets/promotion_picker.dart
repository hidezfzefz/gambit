import 'package:dartchess/dartchess.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// Bottom sheet asking which piece a pawn should promote to.
Future<Role?> showPromotionPicker(BuildContext context, Side color) {
  const options = [Role.queen, Role.rook, Role.bishop, Role.knight];
  return showModalBottomSheet<Role>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      final theme = Theme.of(context);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Promote to', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: options.map((role) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.pop(context, role),
                    child: Container(
                      width: 68,
                      height: 92,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: theme.colorScheme.outlineVariant),
                        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            pieceGlyph(role),
                            style: TextStyle(
                              fontFamily: 'GambitPieces',
                              fontSize: 44,
                              height: 1.0,
                              color: color == Side.white ? const Color(0xFFFAF7EF) : const Color(0xFF27221E),
                              shadows: [
                                Shadow(
                                  color: color == Side.white ? const Color(0xFF2A241E) : const Color(0xFFE9E1D4),
                                  blurRadius: 2,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(role.name[0].toUpperCase() + role.name.substring(1), style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      );
    },
  );
}
