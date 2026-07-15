import 'package:flutter/material.dart';

import 'package:mentorix/data/app_database.dart';
import 'package:mentorix/screens/settings_screen.dart';
import 'package:mentorix/services/import_export_service.dart';

class DatabaseScreen extends StatefulWidget {
  const DatabaseScreen({super.key, this.allowImport = true});

  final bool allowImport;

  @override
  State<DatabaseScreen> createState() => _DatabaseScreenState();
}

class _DatabaseScreenState extends State<DatabaseScreen> {
  final _service = ImportExportService();
  final _database = AppDatabase.instance;

  late Future<PortableDatabaseSummary> _summaryFuture;
  bool _busy = false;
  ImportProgress? _progress;

  @override
  void initState() {
    super.initState();
    _reloadSummary();
  }

  void _reloadSummary() {
    _summaryFuture = _loadSummary();
  }

  Future<PortableDatabaseSummary> _loadSummary() async {
    final path = await _database.databaseFilePath;
    return _database.inspectPortableDatabase(path);
  }

  Future<void> _import() async {
    if (_busy || !widget.allowImport) return;
    setState(() {
      _busy = true;
      _progress = const ImportProgress(
        done: 0,
        total: 0,
        stage: 'Оберіть файл .mentorixdb',
      );
    });

    try {
      final result = await _service.importQuestionsFromPickedFile(
        databaseOnly: true,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() => _progress = progress);
        },
      );
      if (!mounted) return;
      if (result.cancelled) {
        _show('Імпорт скасовано.');
      } else {
        final summary = result.databaseSummary;
        if (summary == null) {
          throw const FormatException(
            'Імпорт не повернув підсумок SQLite-бази.',
          );
        }
        setState(_reloadSummary);
        _show('Імпортовано ${summary.questions} питань.');
      }
    } catch (error) {
      if (mounted) _show('Помилка імпорту: $error');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _export() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _progress = const ImportProgress(
        done: 0,
        total: 0,
        stage: 'Підготовка повної бази',
      );
    });

    try {
      final result = await _service.exportDatabaseFile(
        onProgress: (progress) {
          if (!mounted) return;
          setState(() => _progress = progress);
        },
      );
      if (!mounted) return;
      if (result == null) {
        _show('Експорт скасовано.');
      } else {
        _show(
          'Базу з ${result.summary.questions} питаннями збережено.',
        );
      }
    } catch (error) {
      if (mounted) _show('Помилка експорту: $error');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  void _show(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('База даних'),
        actions: [
          IconButton(
            tooltip: 'База даних',
            icon: const Icon(Icons.storage_rounded),
            onPressed: null,
          ),
          IconButton(
            tooltip: 'Персоналізація',
            icon: const Icon(Icons.settings_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [scheme.primary, scheme.secondary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(30),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.storage_rounded, color: Colors.white, size: 40),
                SizedBox(height: 13),
                Text(
                  'База питань Mentorix',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 27,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'Повна база застосунку у форматі .mentorixdb.',
                  style: TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Керування базою',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _busy || !widget.allowImport ? null : _import,
                    icon: const Icon(Icons.upload_file_rounded),
                    label: Text(
                      widget.allowImport
                          ? 'Імпортувати .mentorixdb'
                          : 'Імпорт недоступний під час тесту',
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _export,
                    icon: const Icon(Icons.download_rounded),
                    label: const Text('Експортувати повну БД'),
                  ),
                  if (_progress != null) ...[
                    const SizedBox(height: 16),
                    _DatabaseProgress(progress: _progress!),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          FutureBuilder<PortableDatabaseSummary>(
            future: _summaryFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Card(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                );
              }
              if (snapshot.hasError || !snapshot.hasData) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Text(
                      'Не вдалося прочитати поточну БД: ${snapshot.error}',
                    ),
                  ),
                );
              }
              return _CurrentDatabaseCard(summary: snapshot.data!);
            },
          ),
          const SizedBox(height: 14),
          const _ImportGuideCard(),
        ],
      ),
    );
  }
}

class _DatabaseProgress extends StatelessWidget {
  const _DatabaseProgress({required this.progress});

  final ImportProgress progress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasQuestionTotal = progress.total > 0;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withOpacity(0.55),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.primary.withOpacity(0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  progress.stage,
                  style: const TextStyle(fontWeight: FontWeight.w900),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (hasQuestionTotal)
                Text(
                  '${progress.percent}%',
                  style: TextStyle(
                    color: scheme.primary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 9),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress.value,
              minHeight: 9,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            hasQuestionTotal
                ? '${progress.done} із ${progress.total} питань перевірено · залишилось ${progress.remaining}'
                : 'Підготовка файла…',
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _CurrentDatabaseCard extends StatelessWidget {
  const _CurrentDatabaseCard({required this.summary});

  final PortableDatabaseSummary summary;

  static const _languageNames = <String, String>{
    'en': 'Англійська мова',
    'de': 'Німецька мова',
    'fr': 'Французька мова',
    'es': 'Іспанська мова',
    'unknown': 'Мова не визначена',
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final eviEntries = <MapEntry<String, int>>[];
    for (final code in const ['en', 'de', 'fr', 'es', 'unknown']) {
      final count = summary.eviQuestionsByLanguage[code];
      if (count != null && count > 0) {
        eviEntries.add(MapEntry(code, count));
      }
    }
    for (final entry in summary.eviQuestionsByLanguage.entries) {
      if (!eviEntries.any((item) => item.key == entry.key)) {
        eviEntries.add(entry);
      }
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: scheme.primaryContainer,
                  foregroundColor: scheme.onPrimaryContainer,
                  child: const Icon(Icons.verified_rounded),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Поточна база',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Chip(label: Text('v${summary.schemaVersion}')),
              ],
            ),
            const SizedBox(height: 18),
            _ExamHeader(
              icon: Icons.psychology_alt_rounded,
              title: 'ТЗНК',
              count: summary.tznkQuestions,
            ),
            const Divider(height: 28),
            const _SectionTitle(title: 'ЄВІ'),
            const SizedBox(height: 8),
            if (eviEntries.isEmpty)
              const _EmptyCount()
            else
              for (final entry in eviEntries)
                _CountRow(
                  title: _languageNames[entry.key] ?? entry.key.toUpperCase(),
                  count: entry.value,
                ),
            const Divider(height: 28),
            const _SectionTitle(title: 'ЄФВВ'),
            const SizedBox(height: 8),
            if (summary.efvvQuestionsBySubject.isEmpty)
              const _EmptyCount()
            else
              for (final entry in summary.efvvQuestionsBySubject.entries)
                _CountRow(title: entry.key, count: entry.value),
          ],
        ),
      ),
    );
  }
}

class _ExamHeader extends StatelessWidget {
  const _ExamHeader({
    required this.icon,
    required this.title,
    required this.count,
  });

  final IconData icon;
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, color: scheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
        ),
        Text(
          '$count питань',
          style: TextStyle(
            color: scheme.primary,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
    );
  }
}

class _CountRow extends StatelessWidget {
  const _CountRow({required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '$count',
            style: TextStyle(
              color: scheme.primary,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyCount extends StatelessWidget {
  const _EmptyCount();

  @override
  Widget build(BuildContext context) {
    return Text(
      'Немає питань',
      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
    );
  }
}

class _ImportGuideCard extends StatelessWidget {
  const _ImportGuideCard();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Як імпортувати базу',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
            SizedBox(height: 12),
            _GuideStep(number: '1', text: 'Натисніть «Імпортувати .mentorixdb».'),
            _GuideStep(number: '2', text: 'Оберіть файл бази Mentorix.'),
            _GuideStep(number: '3', text: 'Дочекайтеся завершення перевірки.'),
          ],
        ),
      ),
    );
  }
}

class _GuideStep extends StatelessWidget {
  const _GuideStep({required this.number, required this.text});

  final String number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: scheme.primaryContainer,
            foregroundColor: scheme.onPrimaryContainer,
            child: Text(
              number,
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                text,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
