import 'package:material_ui/material_ui.dart';

import '../../../domain/privacy/legal_info.dart';
import '../../../domain/privacy/privacy_policy.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';

/// Abre la política por encima de todo (desde el registro o la aceptación).
Future<void> showPrivacyPolicy(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => const PrivacyPolicyPage(),
      ),
    );

/// La política completa, dentro de la app y sin internet (D73).
class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text(PrivacyPolicy.title)),
      body: SelectionArea(
        child: PageListView(
          padding: pageInsets(
            context,
            const EdgeInsets.fromLTRB(16, 8, 16, 32),
          ),
          children: [
            Text(
              'Versión ${PrivacyPolicy.version} · '
              'Vigente desde el ${LegalInfo.effectiveDate}',
              style: styles.bodySmall,
            ),
            const SizedBox(height: 16),
            const PrivacySummary(),
            for (final section in PrivacyPolicy.sections) ...[
              const SizedBox(height: 20),
              Semantics(
                header: true,
                child: Text(section.title, style: styles.titleMedium),
              ),
              const SizedBox(height: 8),
              for (final block in section.blocks)
                switch (block) {
                  PolicyText(:final text) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(text, style: styles.bodyMedium),
                  ),
                  PolicyList(:final items) => Column(
                    children: [
                      for (final (:title, :text) in items)
                        _Bullet(title: title, text: text),
                    ],
                  ),
                },
            ],
          ],
        ),
      ),
    );
  }
}

/// Lo esencial de la política.
class PrivacySummary extends StatelessWidget {
  const PrivacySummary({this.items = PrivacyPolicy.summary, super.key});

  final List<String> items;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(children: [for (final text in items) _Bullet(text: text)]),
    ),
  );
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.text, this.title});

  final String? title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Text('•  ', style: style)),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  if (title case final title?)
                    TextSpan(
                      text: '$title: ',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  TextSpan(text: text),
                ],
              ),
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}
