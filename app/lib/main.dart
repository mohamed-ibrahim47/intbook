import 'package:flutter/material.dart';

void main() => runApp(const IntBookApp());

/// Placeholder shell; the real UI arrives in M4 (see PLAN.md).
class IntBookApp extends StatelessWidget {
  const IntBookApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'IntBook',
      home: Scaffold(body: Center(child: Text('IntBook'))),
    );
  }
}
