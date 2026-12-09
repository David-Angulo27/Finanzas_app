import 'package:material_ui/material_ui.dart';

/// Línea fina entre filas (D62), alineada con el texto y no con el ícono.
class RowDivider extends StatelessWidget {
  const RowDivider({this.indent = iconIndent, super.key});

  /// Filas con un ícono a la izquierda.
  static const iconIndent = 56.0;

  /// Filas con un círculo (avatar o emoji).
  static const avatarIndent = 72.0;

  final double indent;

  @override
  Widget build(BuildContext context) =>
      Divider(height: 1, indent: indent, endIndent: 16);
}

/// [rows] con una [RowDivider] entre cada una.
List<Widget> withDividers(
  Iterable<Widget> rows, {
  double indent = RowDivider.iconIndent,
}) => [
  for (final (i, row) in rows.indexed) ...[
    if (i > 0) RowDivider(indent: indent),
    row,
  ],
];
