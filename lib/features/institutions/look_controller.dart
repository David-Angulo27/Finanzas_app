import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../domain/institutions/account_look.dart';
import '../../domain/institutions/country.dart';
import '../../domain/institutions/institution.dart';
import '../../domain/institutions/institution_detector.dart';

/// Entidad, color y franquicia mientras se edita una cuenta o tarjeta (D63).
/// Reconoce la entidad en [name] cuando el usuario deja de escribir.
class LookController extends ValueNotifier<LookDraft> {
  LookController(this.name, LookDraft initial, {this.country = Countries.home})
    : _seen = name.text,
      super(initial) {
    name.addListener(_onName);
  }

  final TextEditingController name;

  /// País cuyas entidades se proponen y se reconocen en el nombre (D96).
  /// Cambia si se elige una entidad de otro país.
  String country;

  static const _wait = Duration(milliseconds: 300);

  String _seen;
  Timer? _timer;
  Institution? _suggestion;
  final _rejected = <String>{};

  /// Entidad parecida que hay que confirmar.
  Institution? get suggestion => value.institutionManual ? null : _suggestion;

  void _onName() {
    _timer?.cancel();
    // También avisa al mover el cursor: solo interesa si cambió el texto.
    if (name.text != _seen) _timer = Timer(_wait, flush);
  }

  /// Aplica ya lo que falte por reconocer (al guardar).
  void flush() {
    _timer?.cancel();
    if (name.text == _seen) return;
    _seen = name.text;
    final found = detectInstitution(_seen, country: country);
    _suggestion =
        found.confidence == DetectionConfidence.medium &&
            !_rejected.contains(found.institution!.id)
        ? found.institution
        : null;
    value = value.detected(found);
    notifyListeners();
  }

  void answer({required bool yes}) {
    final s = _suggestion;
    if (s == null) return;
    _suggestion = null;
    if (yes) {
      value = value.withInstitution(s);
    } else {
      _rejected.add(s.id);
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    name.removeListener(_onName);
    super.dispose();
  }
}
