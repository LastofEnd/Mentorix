import 'package:flutter/material.dart';

import 'package:mentorix/utils/exam_config.dart';
import 'package:mentorix/models/attempt.dart';
import 'package:mentorix/models/efvv_subject.dart';
import 'package:mentorix/repos/attempt_repository.dart';
import 'package:mentorix/screens/result_screen.dart';
import 'package:mentorix/widgets/global_app_bar_actions.dart';

class EfvvSubjectHistoryScreen extends StatefulWidget {
  const EfvvSubjectHistoryScreen({
    super.key,
    required this.subject,
  });

  final EfvvSubjectAvailability subject;

  @override
  State<EfvvSubjectHistoryScreen> createState() =>
      _EfvvSubjectHistoryScreenState();
}

class _EfvvSubjectHistoryScreenState
    extends State<EfvvSubjectHistoryScreen> {
  final _attempts = AttemptRepository();
  late Future<List<Attempt>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = _attempts.getAttempts(
      ExamType.efvv,
      efvvSubjectId: widget.subject.id,
    );
  }

  Future<void> _openAttempt(Attempt attempt) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ResultScreen(attemptId: attempt.id),
      ),
    );
    if (mounted) setState(_reload);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Історія спроб'),
        actions: [
          GlobalAppBarActions(
            onDatabaseClosed: () {
              if (mounted) setState(_reload);
            },
          ),
        ],
      ),
      body: FutureBuilder<List<Attempt>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _HistoryMessage(
              icon: Icons.error_outline_rounded,
              title: 'Не вдалося завантажити історію',
              text: '${snapshot.error}',
            );
          }

          final attempts = snapshot.data ?? const <Attempt>[];
          final best = attempts.isEmpty
              ? 0
              : attempts
                  .map((attempt) => attempt.score)
                  .reduce((a, b) => a > b ? a : b);
          final average = attempts.isEmpty
              ? 0.0
              : attempts
                      .map((attempt) => attempt.score)
                      .reduce((a, b) => a + b) /
                  attempts.length;

          return RefreshIndicator(
            onRefresh: () async {
              setState(_reload);
              await _future;
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                _HistoryHeader(
                  subject: widget.subject,
                  attemptsCount: attempts.length,
                  best: best,
                  average: average,
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Усі завершені спроби',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Chip(label: Text('${attempts.length}')),
                  ],
                ),
                const SizedBox(height: 10),
                if (attempts.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(18),
                      child: Text(
                        'Для цього предмета ще немає завершених спроб.',
                      ),
                    ),
                  )
                else
                  for (final attempt in attempts)
                    _EfvvAttemptTile(
                      attempt: attempt,
                      onTap: () => _openAttempt(attempt),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _HistoryHeader extends StatelessWidget {
  const _HistoryHeader({
    required this.subject,
    required this.attemptsCount,
    required this.best,
    required this.average,
  });

  final EfvvSubjectAvailability subject;
  final int attemptsCount;
  final int best;
  final double average;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.shadow.withOpacity(0.08),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(
                  Icons.history_rounded,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                  size: 30,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      subject.title,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Історія зберігається окремо для цього предмета.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _HistoryChip(label: 'Спроб', value: '$attemptsCount'),
              _HistoryChip(label: 'Кращий', value: '$best'),
              _HistoryChip(
                label: 'Середній',
                value: average.toStringAsFixed(1),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HistoryChip extends StatelessWidget {
  const _HistoryChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$label: $value',
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
    );
  }
}

class _EfvvAttemptTile extends StatelessWidget {
  const _EfvvAttemptTile({
    required this.attempt,
    required this.onTap,
  });

  final Attempt attempt;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final finishedAt = attempt.finishedAt ?? attempt.startedAt;
    final percent = attempt.maxScore == 0
        ? 0.0
        : attempt.score / attempt.maxScore;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              SizedBox(
                width: 54,
                height: 54,
                child: CircularProgressIndicator(
                  value: percent.clamp(0.0, 1.0).toDouble(),
                  strokeWidth: 7,
                  backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _modeTitle(attempt.mode),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${attempt.score}/${attempt.maxScore} балів',
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${_formatDate(finishedAt)} • правильних '
                      '${attempt.correctCount}/${attempt.totalQuestions}',
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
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

  String _modeTitle(AttemptMode mode) {
    switch (mode) {
      case AttemptMode.official:
        return 'Офіційний тест';
      case AttemptMode.training:
        return 'Тренувальний тест';
      case AttemptMode.mistakeReview:
        return 'Повторення помилок';
    }
  }

  String _formatDate(DateTime date) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(date.day)}.${two(date.month)}.${date.year} '
        '${two(date.hour)}:${two(date.minute)}';
  }
}

class _HistoryMessage extends StatelessWidget {
  const _HistoryMessage({
    required this.icon,
    required this.title,
    required this.text,
  });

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
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.35),
            ),
          ],
        ),
      ),
    );
  }
}
