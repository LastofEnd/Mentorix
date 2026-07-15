import 'package:flutter/material.dart';

import 'package:mentorix/utils/answer_display.dart';
import 'package:mentorix/utils/evi_structure.dart';
import 'package:mentorix/utils/exam_config.dart';
import 'package:mentorix/utils/question_type.dart';
import 'package:mentorix/models/answer_option.dart';
import 'package:mentorix/models/attempt.dart';
import 'package:mentorix/models/attempt_answer.dart';
import 'package:mentorix/models/question.dart';
import 'package:mentorix/models/question_visual.dart';
import 'package:mentorix/repos/attempt_repository.dart';
import 'package:mentorix/repos/question_repository.dart';
import 'package:mentorix/services/test_builder.dart';
import 'package:mentorix/screens/test_screen.dart';
import 'package:mentorix/screens/question_visual_view.dart';
import 'package:mentorix/widgets/global_app_bar_actions.dart';

class ResultScreen extends StatefulWidget {
  const ResultScreen({super.key, required this.attemptId});

  final int attemptId;

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  final _attemptRepository = AttemptRepository();
  final _questionRepository = QuestionRepository();
  final _testBuilder = TestBuilder();
  var _startingMistakes = false;

  late Future<_ResultData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_ResultData> _load() async {
    final attempt = await _attemptRepository.getAttempt(widget.attemptId);
    final questions = await _questionRepository.getQuestionsForAttempt(widget.attemptId);
    final answers = await _attemptRepository.getAnswersMap(widget.attemptId);
    final sectionResults = attempt.examType == ExamType.efvv
        ? await _attemptRepository.getEfvvSectionResults(widget.attemptId)
        : const <Map<String, Object?>>[];
    return _ResultData(
      attempt: attempt,
      questions: questions,
      selectedAnswers: answers,
      sectionResults: sectionResults,
    );
  }

  Future<void> _repeatEfvvMistakes(_ResultData data) async {
    final subjectId = data.attempt.efvvSubjectId;
    if (subjectId == null || _startingMistakes) return;
    setState(() => _startingMistakes = true);
    try {
      final attemptId = await _testBuilder.buildWrongOnlyAttempt(
        ExamType.efvv,
        efvvSubjectId: subjectId,
      );
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => TestScreen(attemptId: attemptId)),
      );
    } catch (error) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Немає питань для повторення'),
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
      if (mounted) setState(() => _startingMistakes = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Результат тесту'),
        actions: [
          GlobalAppBarActions(
            onDatabaseClosed: () {
              if (mounted) setState(() => _future = _load());
            },
          ),
        ],
      ),
      body: FutureBuilder<_ResultData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return Center(child: Text('Помилка: ${snapshot.error}'));
          }

          final data = snapshot.data!;
          final skippedCount = data.questions
              .where((question) => data.selectedAnswers[question.id] == null)
              .length;
          final wrongCount = data.questions
              .where((question) {
                final answer = data.selectedAnswers[question.id];
                return answer != null && !answer.isCorrect;
              })
              .length;

          final usesOfficialTznkNavigation =
              data.attempt.examType == ExamType.tznk &&
              !data.attempt.isMistakeReview;
          final reviewBlocks = _buildReviewBlocks(
            data.questions,
            forceIndividual: data.attempt.isMistakeReview,
          );
          final reviewCount = usesOfficialTznkNavigation
              ? reviewBlocks.length
              : data.questions.length;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              _ResultHero(
                data: data,
                wrongCount: wrongCount,
                skippedCount: skippedCount,
              ),
              const SizedBox(height: 18),
              if (data.attempt.examType == ExamType.efvv) ...[
                _EfvvBreakdown(
                  title: 'Результат за розділами',
                  rows: data.sectionResults,
                ),
                const SizedBox(height: 14),
                _EfvvMistakeList(
                  questions: data.questions,
                  selectedAnswers: data.selectedAnswers,
                ),
                const SizedBox(height: 18),
              ],
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Перевірка всіх завдань',
                      style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
                    ),
                  ),
                  Chip(label: Text('$reviewCount')),
                ],
              ),
              const SizedBox(height: 10),
              for (var index = 0; index < reviewBlocks.length; index++)
                _AnswerReviewBlock(
                  block: reviewBlocks[index],
                  navigationTaskNumber: index + 1,
                  isTznk: usesOfficialTznkNavigation,
                  selectedAnswers: data.selectedAnswers,
                ),
              const SizedBox(height: 18),
              if (data.attempt.examType == ExamType.efvv) ...[
                FilledButton.icon(
                  onPressed: _startingMistakes ? null : () => _repeatEfvvMistakes(data),
                  icon: const Icon(Icons.replay_rounded),
                  label: Text(_startingMistakes
                      ? 'Створення тесту…'
                      : 'Повторити помилки цього предмета'),
                ),
                const SizedBox(height: 10),
              ],
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.arrow_back_rounded),
                label: const Text('Повернутися'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ResultHero extends StatelessWidget {
  const _ResultHero({
    required this.data,
    required this.wrongCount,
    required this.skippedCount,
  });

  final _ResultData data;
  final int wrongCount;
  final int skippedCount;

  @override
  Widget build(BuildContext context) {
    final attempt = data.attempt;
    final percent = attempt.maxScore == 0 ? 0.0 : (attempt.score / attempt.maxScore * 100);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Theme.of(context).colorScheme.primary,
            Theme.of(context).colorScheme.secondary,
          ],
        ),
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.primary.withOpacity(0.22),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            attempt.examType == ExamType.evi && attempt.languageCode != null
                ? '${attempt.examType.shortTitle} · ${EviLanguage.fromCode(attempt.languageCode).titleUk}'
                : attempt.examType == ExamType.efvv && attempt.efvvSubjectTitle != null
                    ? 'ЄФВВ · ${attempt.efvvSubjectTitle}'
                    : attempt.examType.shortTitle,
            style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            '${attempt.score}/${attempt.maxScore} балів',
            style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: percent / 100,
              minHeight: 11,
              backgroundColor: Colors.white.withOpacity(0.22),
              valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
            ),
          ),
          const SizedBox(height: 13),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (attempt.isMistakeReview)
                const _GlassChip(text: 'Режим: повторення помилок'),
              if (attempt.mode == AttemptMode.training)
                const _GlassChip(text: 'Режим: тренування'),
              _GlassChip(text: 'Правильних: ${attempt.correctCount}'),
              _GlassChip(text: 'Неправильних: $wrongCount'),
              _GlassChip(text: 'Не встиг/не вибрано: $skippedCount'),
              _GlassChip(text: 'Результат: ${percent.toStringAsFixed(1)}%'),
            ],
          ),
        ],
      ),
    );
  }
}

class _EfvvBreakdown extends StatelessWidget {
  const _EfvvBreakdown({required this.title, required this.rows, this.compact = false});

  final String title;
  final List<Map<String, Object?>> rows;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            if (rows.isEmpty)
              const Text('Дані відсутні.')
            else
              for (final row in rows) ...[
                Builder(builder: (context) {
                  final total = (row['total'] as num?)?.toInt() ?? 0;
                  final correct = (row['correct'] as num?)?.toInt() ?? 0;
                  final percent = total == 0 ? 0.0 : correct * 100 / total;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 11),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${row['title']}',
                                maxLines: compact ? 2 : 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text('$correct/$total · ${percent.toStringAsFixed(1)}%'),
                          ],
                        ),
                        const SizedBox(height: 5),
                        LinearProgressIndicator(value: percent / 100, minHeight: 7),
                      ],
                    ),
                  );
                }),
              ],
          ],
        ),
      ),
    );
  }
}

class _EfvvMistakeList extends StatelessWidget {
  const _EfvvMistakeList({
    required this.questions,
    required this.selectedAnswers,
  });

  final List<Question> questions;
  final Map<int, AttemptAnswer> selectedAnswers;

  @override
  Widget build(BuildContext context) {
    final mistakes = <({int number, Question question, AttemptAnswer? answer})>[];
    for (var index = 0; index < questions.length; index++) {
      final question = questions[index];
      final answer = selectedAnswers[question.id];
      if (answer == null || !answer.isCorrect) {
        mistakes.add((number: index + 1, question: question, answer: answer));
      }
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Помилки та пропуски',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
                  ),
                ),
                Chip(label: Text('${mistakes.length}')),
              ],
            ),
            const SizedBox(height: 10),
            if (mistakes.isEmpty)
              const Text('Усі завдання виконано правильно.')
            else
              for (final item in mistakes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 46,
                        child: Text(
                          '№${item.number}',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          [
                            item.answer == null ? 'Пропущено' : 'Неправильно',
                            if ((item.question.efvvSectionTitle ?? '').trim().isNotEmpty)
                              item.question.efvvSectionTitle!,
                            if ((item.question.efvvTopicTitle ?? '').trim().isNotEmpty)
                              item.question.efvvTopicTitle!,
                          ].join(' · '),
                          style: TextStyle(
                            color: item.answer == null
                                ? Theme.of(context).colorScheme.tertiary
                                : Theme.of(context).colorScheme.error,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _GlassChip extends StatelessWidget {
  const _GlassChip({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.18),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
    );
  }
}


List<_ReviewBlock> _buildReviewBlocks(
  List<Question> questions, {
  bool forceIndividual = false,
}) {
  final blocks = <_ReviewBlock>[];
  var index = 0;
  while (index < questions.length) {
    final question = questions[index];
    if (forceIndividual) {
      blocks.add(_ReviewBlock(index, index + 1, [question]));
      index++;
      continue;
    }
    final isSingleNavigationTask = question.groupId != null &&
        !EviStructure.isGroupedPresentation(question.groupPresentationMode);
    if (question.examType == ExamType.efvv ||
        question.groupId == null ||
        isSingleNavigationTask) {
      blocks.add(_ReviewBlock(index, index + 1, [question]));
      index++;
      continue;
    }

    var end = index + 1;
    while (end < questions.length && questions[end].groupId == question.groupId) {
      end++;
    }
    blocks.add(_ReviewBlock(index, end, questions.sublist(index, end)));
    index = end;
  }
  return blocks;
}

class _ReviewBlock {
  const _ReviewBlock(this.startIndex, this.endExclusive, this.questions);

  final int startIndex;
  final int endExclusive;
  final List<Question> questions;

  bool get isGrouped => questions.length > 1;

  String get titleLabel => isGrouped ? '${startIndex + 1}–$endExclusive' : '${startIndex + 1}';
}

class _AnswerReviewBlock extends StatelessWidget {
  const _AnswerReviewBlock({
    required this.block,
    required this.navigationTaskNumber,
    required this.isTznk,
    required this.selectedAnswers,
  });

  final _ReviewBlock block;
  final int navigationTaskNumber;
  final bool isTznk;
  final Map<int, AttemptAnswer> selectedAnswers;

  @override
  Widget build(BuildContext context) {
    final first = block.questions.first;
    if (!block.isGrouped) {
      return _AnswerReviewCard(
        taskNumber: isTznk ? navigationTaskNumber : block.startIndex + 1,
        question: first,
        selectedAnswerId: selectedAnswers[first.id]?.answerId,
      );
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Chip(
                  label: Text(
                    isTznk
                        ? 'Завдання №$navigationTaskNumber'
                        : 'Блок №${block.titleLabel}',
                  ),
                ),
                Chip(label: Text(first.type.title)),
                if ((first.groupTaskKind ?? '').trim().isNotEmpty)
                  Chip(label: Text(first.groupTaskKind!)),
              ],
            ),
            if (first.groupTitle != null && first.groupTitle!.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(first.groupTitle!, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            ],
            if (first.groupPassage != null && first.groupPassage!.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(first.groupPassage!, style: const TextStyle(height: 1.35)),
              ),
            ],
            if (first.groupVisuals.isNotEmpty) ...[
              const SizedBox(height: 10),
              _ReviewVisuals(visuals: first.groupVisuals),
            ],
            const SizedBox(height: 12),
            for (var i = 0; i < block.questions.length; i++)
              _AnswerReviewCard(
                taskNumber: block.startIndex + i + 1,
                question: block.questions[i],
                selectedAnswerId: selectedAnswers[block.questions[i].id]?.answerId,
                showGroupContext: false,
              ),
          ],
        ),
      ),
    );
  }
}

class _AnswerReviewCard extends StatelessWidget {
  const _AnswerReviewCard({
    required this.taskNumber,
    required this.question,
    required this.selectedAnswerId,
    this.showGroupContext = true,
  });

  final int taskNumber;
  final Question question;
  final int? selectedAnswerId;
  final bool showGroupContext;

  AnswerOption? _findAnswer(int? id) {
    if (id == null) return null;
    for (final answer in question.answers) {
      if (answer.id == id) return answer;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final selected = _findAnswer(selectedAnswerId);
    final correct = question.correctAnswer;
    final selectedIndex = selected == null
        ? -1
        : question.answers.indexWhere((answer) => answer.id == selected.id);
    final correctIndex = correct == null
        ? -1
        : question.answers.indexWhere((answer) => answer.id == correct.id);
    final selectedLabel = selected == null
        ? ''
        : question.type == QuestionType.matching
            ? selected.label
            : answerDisplayLabel(selectedIndex);
    final correctLabel = correct == null
        ? ''
        : question.type == QuestionType.matching
            ? correct.label
            : answerDisplayLabel(correctIndex);
    final isCorrect = selected != null && selected.isCorrect;
    final scheme = Theme.of(context).colorScheme;
    final statusColor = selected == null
        ? scheme.onTertiaryContainer
        : isCorrect
            ? scheme.onPrimaryContainer
            : scheme.onErrorContainer;
    final statusBg = selected == null
        ? scheme.tertiaryContainer
        : isCorrect
            ? scheme.primaryContainer
            : scheme.errorContainer;
    final statusText = selected == null
        ? 'Не вибрано / не встиг'
        : isCorrect
            ? 'Правильно'
            : 'Неправильно';

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    'Завдання №$taskNumber',
                    style: TextStyle(fontWeight: FontWeight.w900, color: statusColor),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    statusText,
                    style: TextStyle(fontWeight: FontWeight.w900, color: statusColor),
                  ),
                ),
                Text(
                  question.type.title,
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontWeight: FontWeight.w700),
                ),
                if (question.efvvSectionTitle != null)
                  Chip(label: Text(question.efvvSectionTitle!)),
                if (question.efvvTopicTitle != null)
                  Chip(label: Text(question.efvvTopicTitle!)),
              ],
            ),
            if (showGroupContext &&
                question.examType != ExamType.efvv &&
                question.groupTitle != null &&
                question.groupTitle!.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(question.groupTitle!, style: const TextStyle(fontWeight: FontWeight.w900)),
            ],
            if (showGroupContext &&
                question.examType != ExamType.efvv &&
                question.groupPassage != null &&
                question.groupPassage!.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(question.groupPassage!, style: const TextStyle(height: 1.35)),
              ),
            ],
            if (showGroupContext && question.groupVisuals.isNotEmpty) ...[
              const SizedBox(height: 10),
              _ReviewVisuals(visuals: question.groupVisuals),
            ],
            if (question.visuals.isNotEmpty) ...[
              const SizedBox(height: 10),
              _ReviewVisuals(visuals: question.visuals),
            ],
            const SizedBox(height: 12),
            Text(
              question.text,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, height: 1.25),
            ),
            const SizedBox(height: 14),
            _AnswerLine(
              title: 'Моя відповідь',
              value: selected == null
                  ? 'Не вибрано / не встиг'
                  : '$selectedLabel. ${selected.text}',
              icon: selected == null
                  ? Icons.hourglass_empty_rounded
                  : isCorrect
                      ? Icons.check_circle_rounded
                      : Icons.cancel_rounded,
              color: statusColor,
              background: statusBg,
            ),
            if (selected != null && selected.visuals.isNotEmpty) ...[
              const SizedBox(height: 8),
              _ReviewVisuals(visuals: selected.visuals),
            ],
            const SizedBox(height: 8),
            _AnswerLine(
              title: 'Правильна відповідь',
              value: correct == null
                  ? 'Не вказано'
                  : '$correctLabel. ${correct.text}',
              icon: Icons.verified_rounded,
              color: scheme.onPrimaryContainer,
              background: scheme.primaryContainer,
            ),
            if (correct != null && correct.visuals.isNotEmpty) ...[
              const SizedBox(height: 8),
              _ReviewVisuals(visuals: correct.visuals),
            ],
            const SizedBox(height: 8),
            _AnswerLine(
              title: 'Пояснення',
              value: question.explanation.trim().isEmpty
                  ? 'Пояснення для цього питання не додано.'
                  : question.explanation.trim(),
              icon: Icons.info_outline_rounded,
              color: scheme.onSecondaryContainer,
              background: scheme.secondaryContainer,
            ),
          ],
        ),
      ),
    );
  }
}

class _ReviewVisuals extends StatelessWidget {
  const _ReviewVisuals({required this.visuals});

  final List<QuestionVisual> visuals;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final visual in visuals) ...[
          QuestionVisualCardView(visual: visual, compact: true),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _AnswerLine extends StatelessWidget {
  const _AnswerLine({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    required this.background,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: color, fontWeight: FontWeight.w900)),
                const SizedBox(height: 3),
                Text(value, style: const TextStyle(height: 1.25)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultData {
  const _ResultData({
    required this.attempt,
    required this.questions,
    required this.selectedAnswers,
    required this.sectionResults,
  });

  final Attempt attempt;
  final List<Question> questions;
  final Map<int, AttemptAnswer> selectedAnswers;
  final List<Map<String, Object?>> sectionResults;
}
