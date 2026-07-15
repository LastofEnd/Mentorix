import 'package:flutter/material.dart';

import 'package:mentorix/screens/database_screen.dart';
import 'package:mentorix/screens/settings_screen.dart';

class GlobalAppBarActions extends StatelessWidget {
  const GlobalAppBarActions({
    super.key,
    this.onDatabaseClosed,
    this.databaseImportEnabled = true,
    this.foregroundColor,
    this.compact = false,
  });

  final VoidCallback? onDatabaseClosed;
  final bool databaseImportEnabled;
  final Color? foregroundColor;
  final bool compact;

  Future<void> _openDatabase(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DatabaseScreen(allowImport: databaseImportEnabled),
      ),
    );
    onDatabaseClosed?.call();
  }

  Future<void> _openSettings(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final constraints = compact
        ? const BoxConstraints.tightFor(width: 40, height: 40)
        : null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'База даних',
          constraints: constraints,
          visualDensity: compact ? VisualDensity.compact : null,
          color: foregroundColor,
          onPressed: () => _openDatabase(context),
          icon: const Icon(Icons.storage_rounded),
        ),
        IconButton(
          tooltip: 'Персоналізація',
          constraints: constraints,
          visualDensity: compact ? VisualDensity.compact : null,
          color: foregroundColor,
          onPressed: () => _openSettings(context),
          icon: const Icon(Icons.settings_rounded),
        ),
      ],
    );
  }
}
