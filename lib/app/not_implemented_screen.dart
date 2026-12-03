import 'package:flutter/material.dart';
import './i18n.dart';

/// Honest placeholder: states clearly that a destination is not implemented yet (no fake features).
class NotImplementedScreen extends StatelessWidget {
  const NotImplementedScreen({super.key, required this.title, required this.milestone, required this.features});

  final String title, milestone;
  final List<String> features;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        Icon(Icons.construction_outlined, size: 48, color: Theme.of(context).colorScheme.outline),
        const SizedBox(height: 16),
        Text(tr('Not implemented yet'), style: t.titleLarge),
        const SizedBox(height: 8),
        Text('Planned for $milestone:', style: t.bodyMedium),
        const SizedBox(height: 8),
        for (final f in features) ListTile(dense: true, leading: const Icon(Icons.radio_button_unchecked, size: 18), title: Text(f)),
      ]),
    );
  }
}
