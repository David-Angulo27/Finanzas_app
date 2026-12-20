import 'package:material_ui/material_ui.dart';

/// Lista de una pantalla con `GlassAppBar` (D80): empieza debajo de la barra y
/// al desplazarse pasa por detrás de ella. La lista sabe que esa franja está
/// tapada, así que un campo con el foco (o lo que señale el lector de
/// pantalla) nunca queda escondido detrás del vidrio.
class PageListView extends ListView {
  PageListView({required EdgeInsets super.padding, super.children, super.key});

  PageListView.builder({
    required EdgeInsets super.padding,
    required super.itemBuilder,
    super.itemCount,
    super.itemExtent,
    super.key,
  }) : super.builder();

  @override
  List<Widget> buildSlivers(BuildContext context) {
    final covered = MediaQuery.paddingOf(context).top;
    return [
      if (covered > 0)
        SliverPersistentHeader(pinned: true, delegate: _Covered(covered)),
      ...super.buildSlivers(context),
    ];
  }
}

/// Franja fija y vacía del alto de la barra.
class _Covered extends SliverPersistentHeaderDelegate {
  const _Covered(this.height);

  final double height;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      const SizedBox.expand();

  @override
  bool shouldRebuild(_Covered old) => old.height != height;
}
