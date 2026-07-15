import 'package:flutter/material.dart';

import 'package:mentorix/utils/evi_structure.dart';
import 'package:mentorix/utils/exam_config.dart';
import 'package:mentorix/utils/tznk_structure.dart';
import 'package:mentorix/models/attempt.dart';
import 'package:mentorix/repos/attempt_repository.dart';
import 'package:mentorix/services/test_builder.dart';
import 'package:mentorix/screens/result_screen.dart';
import 'package:mentorix/widgets/global_app_bar_actions.dart';
import 'package:mentorix/screens/test_screen.dart';

class ExamScreen extends StatefulWidget {
  const ExamScreen({
    super.key,
    required this.examType,
    this.languageCode,
  });

  final ExamType examType;
  final String? languageCode;

  @override
  State<ExamScreen> createState() => _ExamScreenState();
}

class _ExamScreenState extends State<ExamScreen> {
  final _attemptRepository = AttemptRepository();
  final _testBuilder = TestBuilder();

  late Future<List<Attempt>> _attemptsFuture;
  var _isStarting = false;

  EviLanguage? get _language => widget.examType == ExamType.evi
      ? EviLanguage.tryFromCode(widget.languageCode)
      : null;

  @override
  void initState() {
    super.initState();
    _loadAttempts();
  }

  void _loadAttempts() {
    _attemptsFuture = _attemptRepository.getAttempts(
      widget.examType,
      languageCode: _language?.code,
    );
  }

  Future<void> _startOfficialTest() async {
    await _startTest(
      () => _testBuilder.buildOfficialAttempt(
        widget.examType,
        languageCode: _language?.code,
      ),
    );
  }

  Future<void> _startWrongOnlyTest() async {
    await _startTest(
      () => _testBuilder.buildWrongOnlyAttempt(
        widget.examType,
        languageCode: _language?.code,
      ),
    );
  }

  Future<void> _startTest(Future<int> Function() builder) async {
    setState(() => _isStarting = true);
    try {
      final attemptId = await builder();
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => TestScreen(attemptId: attemptId)),
      );
      if (!mounted) return;
      setState(_loadAttempts);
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
      if (mounted) setState(() => _isStarting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rule = ExamRules.of(widget.examType);
    final language = _language;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          language == null
              ? widget.examType.shortTitle
              : '${widget.examType.shortTitle} · ${language.titleUk}',
        ),
        actions: [
          GlobalAppBarActions(
            onDatabaseClosed: () {
              if (mounted) setState(_loadAttempts);
            },
          ),
        ],
      ),
      body: FutureBuilder<List<Attempt>>(
        future: _attemptsFuture,
        builder: (context, snapshot) {
          final attempts = snapshot.data ?? const <Attempt>[];
          final best = attempts.isEmpty
              ? 0
              : attempts.map((a) => a.score).reduce((a, b) => a > b ? a : b);
          final average = attempts.isEmpty
              ? 0.0
              : attempts.map((a) => a.score).reduce((a, b) => a + b) /
                  attempts.length;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _ExamHero(
                examType: widget.examType,
                language: language,
                rule: rule,
                attemptsCount: attempts.length,
                best: best,
                average: average,
                busy: _isStarting,
                onStart: _startOfficialTest,
                onWrong: _startWrongOnlyTest,
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Історія спроб',
                      style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
                    ),
                  ),
                  Chip(label: Text('${attempts.length}')),
                ],
              ),
              const SizedBox(height: 10),
              if (snapshot.connectionState == ConnectionState.waiting)
                const Center(child: CircularProgressIndicator())
              else if (attempts.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(18),
                    child: Text('Поки немає завершених спроб.'),
                  ),
                )
              else
                for (final attempt in attempts) _AttemptTile(attempt: attempt),
            ],
          );
        },
      ),
    );
  }
}

class _ExamHero extends StatelessWidget {
  const _ExamHero({
    required this.examType,
    required this.language,
    required this.rule,
    required this.attemptsCount,
    required this.best,
    required this.average,
    required this.busy,
    required this.onStart,
    required this.onWrong,
  });

  final ExamType examType;
  final EviLanguage? language;
  final ExamRule rule;
  final int attemptsCount;
  final int best;
  final double average;
  final bool busy;
  final VoidCallback onStart;
  final VoidCallback onWrong;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.shadow.withOpacity(0.08),
            blurRadius: 24,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(21),
                ),
                child: Icon(
                  examType == ExamType.evi
                      ? Icons.language_rounded
                      : Icons.school_rounded,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                  size: 34,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      language?.titleUk ?? examType.shortTitle,
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      language == null
                          ? examType.fullTitle
                          : '${language!.nativeTitle} · іноземна мова ЄВІ',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        height: 1.25,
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
              _InfoChip(label: 'Час', value: '${examType.durationMinutes} хв'),
              _InfoChip(label: 'Спроб', value: '$attemptsCount'),
              _InfoChip(label: 'Кращий', value: '$best'),
              _InfoChip(label: 'Середній', value: average.toStringAsFixed(1)),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              _ruleText(rule),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: busy ? null : onStart,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(busy ? 'Готуємо тест...' : 'Почати тест'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: busy ? null : onWrong,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Повторити помилки'),
          ),
          const SizedBox(height: 8),
          Text(
            'Формується окремий тест до 100 питань з невиправлених помилок '
            'останніх 10 завершених спроб. Якщо питання хоча б раз виконано '
            'правильно, воно більше не додається.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12.5,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  String _ruleText(ExamRule rule) {
    if (examType == ExamType.evi) {
      return 'Формула тесту: ${EviStructure.scoredItemCount} завдань, '
          '${EviStructure.durationMinutes} хвилин. Читання: завдання 1–6 — '
          'шість окремих коротких текстів зі спільними варіантами A–H; '
          'завдання 7–11 — один великий текст із п’ятьма питаннями. '
          'Використання мови: 10 лексичних і 9 граматичних пропусків.';
    }
    if (examType == ExamType.tznk) {
      return 'Формула тесту: ${TznkStructure.navigationTaskCount} завдань у навігації, '
          '${TznkStructure.scoredItemCount} оцінювані відповіді. Перші 4 завдання — '
          'мікротексти з 10 пропусками, інші 23 — з вибором однієї відповіді.';
    }
    final parts = <String>[];
    if (rule.matchingCount > 0) parts.add('${rule.matchingCount} відповідностей');
    if (rule.gapCount > 0) parts.add('${rule.gapCount} пропусків');
    if (rule.microtextGroupCount > 0) {
      parts.add('${rule.microtextGroupCount} мікротексти');
    }
    if (rule.singleCount > 0) {
      parts.add('${rule.singleCount} з вибором відповіді');
    }
    return 'Формула тесту: ${parts.join(' + ')}.';
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.label, required this.value});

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

class _AttemptTile extends StatelessWidget {
  const _AttemptTile({required this.attempt});

  final Attempt attempt;

  @override
  Widget build(BuildContext context) {
    final finishedAt = attempt.finishedAt ?? attempt.startedAt;
    final percent = attempt.maxScore == 0
        ? 0.0
        : attempt.score / attempt.maxScore;
    final language = EviLanguage.tryFromCode(attempt.languageCode);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ResultScreen(attemptId: attempt.id),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              SizedBox(
                width: 54,
                height: 54,
                child: CircularProgressIndicator(
                  value: percent,
                  strokeWidth: 7,
                  backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (attempt.isMistakeReview) ...[
                      Text(
                        'Повторення помилок',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 3),
                    ] else if (language != null) ...[
                      Text(
                        language.titleUk,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 3),
                    ],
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

  String _formatDate(DateTime date) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(date.day)}.${two(date.month)}.${date.year} '
        '${two(date.hour)}:${two(date.minute)}';
  }
}
