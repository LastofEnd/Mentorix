import 'package:flutter/material.dart';

import 'package:mentorix/utils/evi_structure.dart';
import 'package:mentorix/utils/exam_config.dart';
import 'package:mentorix/repos/question_repository.dart';
import 'package:mentorix/screens/exam_screen.dart';
import 'package:mentorix/widgets/global_app_bar_actions.dart';
import 'package:mentorix/screens/database_screen.dart';

class EviLanguageScreen extends StatefulWidget {
  const EviLanguageScreen({super.key});

  @override
  State<EviLanguageScreen> createState() => _EviLanguageScreenState();
}

class _EviLanguageScreenState extends State<EviLanguageScreen> {
  final QuestionRepository _repository = QuestionRepository();
  late Future<List<EviLanguageAvailability>> _languagesFuture;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _languagesFuture = _repository.getAvailableEviLanguages();
  }

  Future<void> _openDatabase() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const DatabaseScreen()),
    );
    if (!mounted) return;
    setState(_reload);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Оберіть мову ЄВІ'),
        actions: [
          GlobalAppBarActions(
            onDatabaseClosed: () {
              if (mounted) setState(_reload);
            },
          ),
        ],
      ),
      body: FutureBuilder<List<EviLanguageAvailability>>(
        future: _languagesFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _MessageState(
              icon: Icons.error_outline_rounded,
              title: 'Не вдалося прочитати банк ЄВІ',
              message: '${snapshot.error}',
              actionLabel: 'Спробувати ще раз',
              onAction: () => setState(_reload),
            );
          }
          final languages = snapshot.data ?? const <EviLanguageAvailability>[];
          if (languages.isEmpty) {
            return _MessageState(
              icon: Icons.translate_rounded,
              title: 'Немає доступних мов',
              message: 'Імпортуйте .mentorixdb, у якій є питання ЄВІ з мовним кодом en, de, fr або es.',
              actionLabel: 'Відкрити імпорт БД',
              onAction: _openDatabase,
            );
          }

          return RefreshIndicator(
            onRefresh: () async {
              setState(_reload);
              await _languagesFuture;
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Theme.of(context).colorScheme.primary,
                        Theme.of(context).colorScheme.secondary,
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.language_rounded, color: Colors.white, size: 38),
                      SizedBox(height: 12),
                      Text(
                        'Іноземна мова ЄВІ',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 25,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      SizedBox(height: 7),
                      Text(
                        'Показуються лише мови, для яких у локальній SQLite-базі є питання.',
                        style: TextStyle(color: Colors.white70, height: 1.35),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                for (final item in languages) _LanguageCard(item: item),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _LanguageCard extends StatelessWidget {
  const _LanguageCard({required this.item});

  final EviLanguageAvailability item;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ExamScreen(
              examType: ExamType.evi,
              languageCode: item.language.code,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(19),
                ),
                child: Text(
                  item.language.code.toUpperCase(),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                  ),
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.language.titleUk,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                    ),
                    Text(
                      item.language.nativeTitle,
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 7,
                      runSpacing: 6,
                      children: [
                        _Badge(text: '${item.questionCount} питань'),
                        _Badge(text: '${item.groupCount} комплекти'),
                        _Badge(
                          text: item.isComplete ? 'Повна структура' : 'Неповний банк',
                          emphasized: item.isComplete,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, this.emphasized = false});

  final String text;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: emphasized ? Theme.of(context).colorScheme.primaryContainer : Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: emphasized ? Theme.of(context).colorScheme.onPrimaryContainer : Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}

class _MessageState extends StatelessWidget {
  const _MessageState({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 58, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 14),
            Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.4)),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onAction,
              icon: const Icon(Icons.upload_file_rounded),
              label: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}
