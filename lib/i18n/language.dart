import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'rw_app.dart';
import 'rw_phrases.dart';

/// The app's language: English, or Kinyarwanda when the person picks RW.
/// Like the website (`kl_language`), screens are written in English and the
/// words on screen are looked up in a dictionary: the website's phrases
/// (`rw_phrases.dart`, generated from `src/i18n/rw*.js`) plus the app's own
/// (`rw_app.dart`). Anything not in it (dish, kitchen and people's names)
/// stays as it is.
class AppLanguage extends ValueNotifier<String> {
  AppLanguage._() : super('en');

  static final instance = AppLanguage._();
  static const _key = 'kl_language';
  static const _storage = FlutterSecureStorage();

  bool get isRw => value == 'rw';

  /// English phrases seen on screen without Kinyarwanda (debug builds only).
  final Set<String> missing = {};

  Future<void> load() async {
    try {
      final saved = await _storage.read(key: _key);
      if (saved == 'rw' || saved == 'en') value = saved!;
    } catch (_) {}
  }

  Future<void> set(String language) async {
    value = language == 'rw' ? 'rw' : 'en';
    try {
      await _storage.write(key: _key, value: value);
    } catch (_) {}
  }

  static final Map<String, String> _phrases = {
    for (final e in rwPhrases.entries) _norm(e.key): e.value,
    for (final e in rwAppPhrases.entries) _norm(e.key): e.value,
  };

  static String _norm(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// The Kinyarwanda for [english], or null when the dictionary has none.
  String? lookup(String english) {
    final key = _norm(english);
    if (key.isEmpty) return null;
    final hit = _phrases[key];
    if (hit != null) return hit;
    for (final (pattern, to) in rwAppPatterns) {
      final m = pattern.firstMatch(key);
      if (m != null) return to(m, (s) => lookup(s) ?? s);
    }
    // Section titles shown in capitals ("PAST DELIVERIES"): look up the
    // ordinary spelling and keep the capitals.
    if (key == key.toUpperCase() && RegExp('[A-Z]{2}').hasMatch(key)) {
      final lower = key.toLowerCase();
      final sentence = lower[0].toUpperCase() + lower.substring(1);
      final words = lower.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
      final hit = _phrases[sentence] ?? _phrases[words] ?? _phrases[lower];
      if (hit != null) return hit.toUpperCase();
    }
    // "● Delivered": a mark in front of a known word.
    final mark = RegExp(r'^([●•·]\s*)(.+)$').firstMatch(key);
    if (mark != null) {
      final rest = lookup(mark[2]!);
      if (rest != null) return '${mark[1]}$rest';
    }
    return null;
  }

  /// [english] in the current language (keeps the spaces around it).
  String translate(String english) {
    if (!isRw) return english;
    final rw = lookup(english);
    if (rw == null) {
      if (kDebugMode && RegExp('[A-Za-z]{2}').hasMatch(english)) missing.add(_norm(english));
      return english;
    }
    final lead = RegExp(r'^\s*').stringMatch(english) ?? '';
    final tail = RegExp(r'\s*$').stringMatch(english) ?? '';
    return '$lead$rw$tail';
  }
}

/// [english] in the language the person chose.
String tr(String english) => AppLanguage.instance.translate(english);

/// Redraws every screen when the language changes, keeping where each one
/// is (no screen is rebuilt from scratch, nothing typed is lost).
class LanguageScope extends StatefulWidget {
  const LanguageScope({super.key, required this.child});
  final Widget child;

  @override
  State<LanguageScope> createState() => _LanguageScopeState();
}

class _LanguageScopeState extends State<LanguageScope> {
  @override
  void initState() {
    super.initState();
    AppLanguage.instance.addListener(_changed);
  }

  @override
  void dispose() {
    AppLanguage.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// [tr] for an optional label (a field's hint, a tooltip).
String? trn(String? english) => english == null ? null : tr(english);
