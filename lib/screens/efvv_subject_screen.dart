import 'package:flutter/material.dart';

import 'package:mentorix/utils/exam_config.dart';
import 'package:mentorix/models/efvv_subject.dart';
import 'package:mentorix/repos/attempt_repository.dart';
import 'package:mentorix/repos/question_repository.dart';
import 'package:mentorix/services/test_builder.dart';
import 'package:mentorix/widgets/global_app_bar_actions.dart';
import 'package:mentorix/screens/efvv_subject_history_screen.dart';
import 'package:mentorix/screens/test_screen.dart';

class EfvvSubjectScreen extends StatefulWidget {
  const EfvvSubjectScreen({super.key});

  @override
  State<EfvvSubjectScreen> createState() => _EfvvSubjectScreenState();
}

class _EfvvSubjectScreenState extends State<EfvvSubjectScreen> {
  final _questions = QuestionRepository();
  final _attempts = AttemptRepository();
  final _builder = TestBuilder();
  late Future<List<EfvvSubjectAvailability>> _future;
  int? _busySubjectId;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = _questions.getAvailableEfvvSubjects();
  }

  Future<void> _openHistory(EfvvSubjectAvailability subject) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EfvvSubjectHistoryScreen(subject: subject),
      ),
    );
    if (mounted) setState(_reload);
  }

  Future<void> _start(
    EfvvSubjectAvailability subject,
    Future<int> Function() create,
  ) async {
    setState(() => _busySubjectId = subject.id);
    try {
      final attemptId = await create();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => TestScreen(attemptId: attemptId)),
      );
      if (mounted) setState(_reload);
    } catch (error) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Тестування неможливе'),
          content: Text('$error'),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Зрозуміло'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _busySubjectId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Предметні тести ЄФВВ'),
        actions: [
          GlobalAppBarActions(
            onDatabaseClosed: () {
              if (mounted) setState(_reload);
            },
          ),
        ],
      ),
      body: FutureBuilder<List<EfvvSubjectAvailability>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _Message(
              icon: Icons.error_outline_rounded,
              title: 'Не вдалося прочитати банк ЄФВВ',
              text: '${snapshot.error}',
            );
          }
          final subjects = snapshot.data ?? const [];
          if (subjects.isEmpty) {
            return const _Message(
              icon: Icons.inventory_2_outlined,
              title: 'Банк ЄФВВ порожній',
              text: 'Імпортуйте .mentorixdb із питаннями предметних тестів.',
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              setState(_reload);
              await _future;
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                const _IntroCard(),
                const SizedBox(height: 16),
                for (final subject in subjects)
                  FutureBuilder(
                    future: _attempts.getAttempts(
                      ExamType.efvv,
                      efvvSubjectId: subject.id,
                    ),
                    builder: (context, attemptsSnapshot) => _SubjectCard(
                      subject: subject,
                      attemptsCount: attemptsSnapshot.data?.length ?? 0,
                      busy: _busySubjectId == subject.id,
                      onOfficial: () => _start(
                        subject,
                        () => _builder.buildOfficialEfvvAttempt(subject.id),
                      ),
                      onHistory: () => _openHistory(subject),
                      onMistakes: () => _start(
                        subject,
                        () => _builder.buildWrongOnlyAttempt(
                          ExamType.efvv,
                          efvvSubjectId: subject.id,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [scheme.primary, scheme.secondary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ЄФВВ 2026',
            style: TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w900,
            ),
          ),
          SizedBox(height: 8),
          Text(
            'Показуються лише предметні тести ЄФВВ, для яких у локальній SQLite-базі є питання.',
            style: TextStyle(color: Colors.white70, height: 1.35),
          ),
        ],
      ),
    );
  }
}

class _SubjectCard extends StatelessWidget {
  const _SubjectCard({
    required this.subject,
    required this.attemptsCount,
    required this.busy,
    required this.onOfficial,
    required this.onHistory,
    required this.onMistakes,
  });

  final EfvvSubjectAvailability subject;
  final int attemptsCount;
  final bool busy;
  final VoidCallback onOfficial;
  final VoidCallback onHistory;
  final VoidCallback onMistakes;

  @override
  Widget build(BuildContext context) {
    final ready = subject.canBuildOfficial;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: ready
                        ? Theme.of(context).colorScheme.primaryContainer
                        : Theme.of(context).colorScheme.tertiaryContainer,
                    borderRadius: BorderRadius.circular(17),
                  ),
                  child: Icon(
                    ready ? Icons.verified_rounded : Icons.warning_amber_rounded,
                    color: ready
                        ? Theme.of(context).colorScheme.onPrimaryContainer
                        : Theme.of(context).colorScheme.onTertiaryContainer,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(subject.title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 4),
                      Text(
                        ready ? 'Повна структура' : 'Банк неповний — повний тест недоступний',
                        style: TextStyle(
                          color: ready
                        ? Theme.of(context).colorScheme.onPrimaryContainer
                        : Theme.of(context).colorScheme.onTertiaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _InfoChip(text: '${subject.availableQuestions} питань'),
                _InfoChip(text: '${subject.completeSetCount} повних комплектів'),
                _InfoChip(text: 'Програма ${subject.programYear}'),
                _InfoChip(text: '${subject.durationMinutes} хв'),
                _InfoChip(text: '$attemptsCount спроб'),
              ],
            ),
            const SizedBox(height: 15),
            if (busy)
              const LinearProgressIndicator()
            else ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: ready ? onOfficial : null,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Повний офіційний тест'),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: onHistory,
                      icon: const Icon(Icons.history_rounded),
                      label: const Text('Історія'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: onMistakes,
                      icon: const Icon(Icons.replay_rounded),
                      label: const Text('Помилки'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 54, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 14),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Text(text, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.35)),
          ],
        ),
      ),
    );
  }
}
