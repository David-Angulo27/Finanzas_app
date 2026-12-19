/// Error de una regla de negocio. El mensaje está pensado para mostrarse
/// directamente al usuario.
base class DomainException implements Exception {
  const DomainException(this.message);

  final String message;

  @override
  String toString() => message;
}
