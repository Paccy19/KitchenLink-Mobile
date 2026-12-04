import 'package:flutter/material.dart' hide Text;

import 'kl_text.dart';
import 'language.dart';

/// EN / RW, like the website's header switch. The choice is remembered on
/// the phone and every screen follows at once.
class LanguageSwitch extends StatelessWidget {
  const LanguageSwitch({super.key, this.compact = true});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rw = AppLanguage.instance.isRw;
    Widget option(String code, String label) {
      final on = (code == 'rw') == rw;
      return Semantics(
        button: true,
        selected: on,
        label: code == 'rw' ? 'Kinyarwanda' : 'English',
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: () => AppLanguage.instance.set(code),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 14, vertical: compact ? 6 : 8),
            decoration: BoxDecoration(color: on ? scheme.primary : Colors.transparent, borderRadius: BorderRadius.circular(99)),
            child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: on ? scheme.onPrimary : scheme.onSurfaceVariant)),
          ),
        ),
      );
    }

    return ExcludeSemantics(
      excluding: false,
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(border: Border.all(color: scheme.outlineVariant), borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [option('en', 'EN'), option('rw', 'RW')]),
      ),
    );
  }
}

/// A settings row: "Language" with the switch.
class LanguageTile extends StatelessWidget {
  const LanguageTile({super.key});

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(Icons.translate_rounded, color: Theme.of(context).colorScheme.primary),
        title: const Text('Language', style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: const Text('English or Kinyarwanda'),
        trailing: const LanguageSwitch(),
      );
}
