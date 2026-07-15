import 'dart:async';
import 'package:flutter/material.dart';

import 'package:mentorix/utils/answer_display.dart';
import 'package:mentorix/utils/evi_structure.dart';
import 'package:mentorix/utils/exam_config.dart';
import 'package:mentorix/utils/question_type.dart';
import 'package:mentorix/models/answer_option.dart';
import 'package:mentorix/models/question.dart';
import 'package:mentorix/models/question_visual.dart';
import 'package:mentorix/repos/attempt_repository.dart';
import 'package:mentorix/repos/question_repository.dart';
import 'package:mentorix/screens/result_screen.dart';
import 'package:mentorix/screens/question_visual_view.dart';
import 'package:mentorix/widgets/global_app_bar_actions.dart';

class TestScreen extends StatefulWidget {
  const TestScreen({super.key, required this.attemptId});

  final int attemptId;

  @override
  State<TestScreen> createState() => _TestScreenState();
}

class _TestScreenState extends State<TestScreen> {
  final _questionRepository = QuestionRepository();
  final _attemptRepository = AttemptRepository();

  late Future<void> _loadFuture;
  List<Question> _questions = [];
  Map<int, int> _selectedAnswerIds = {};
  var _currentIndex = 0;
  var _remainingSeconds = 0;
  var _isMistakeReview = false;
  String? _efvvSubjectTitle;
  Timer? _timer;
  var _isFinishing = false;
  var _isSavingAnswer = false;

  @override
  void initState() {
    super.initState();
    _loadFuture = _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final attempt = await _attemptRepository.getAttempt(widget.attemptId);
    final questions = await _questionRepository.getQuestionsForAttempt(widget.attemptId);
    final answersMap = await _attemptRepository.getAnswersMap(widget.attemptId);
    setState(() {
      _questions = questions;
      _selectedAnswerIds = {
        for (final entry in answersMap.entries) entry.key: entry.value.answerId,
      };
      _remainingSeconds = attempt.durationSeconds;
      _isMistakeReview = attempt.isMistakeReview;
      _efvvSubjectTitle = attempt.efvvSubjectTitle;
    });
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_remainingSeconds <= 1) {
        timer.cancel();
        _finishTest(auto: true);
      } else {
        setState(() => _remainingSeconds--);
      }
    });
  }

  _DisplayBlock _blockForIndex(int index) {
    if (_questions.isEmpty) return const _DisplayBlock(0, 0, []);
    final safeIndex = index.clamp(0, _questions.length - 1).toInt();
    final question = _questions[safeIndex];

    if (_isMistakeReview) {
      return _DisplayBlock(safeIndex, safeIndex + 1, [question]);
    }

    if (question.examType == ExamType.efvv) {
      return _DisplayBlock(safeIndex, safeIndex + 1, [question]);
    }

    final shouldGroup = question.groupId != null &&
        EviStructure.isGroupedPresentation(question.groupPresentationMode);
    if (shouldGroup) {
      var start = safeIndex;
      var end = safeIndex + 1;

      while (start > 0) {
        final prev = _questions[start - 1];
        if (prev.groupId == question.groupId) {
          start--;
        } else {
          break;
        }
      }

      while (end < _questions.length) {
        final next = _questions[end];
        if (next.groupId == question.groupId) {
          end++;
        } else {
          break;
        }
      }

      return _DisplayBlock(start, end, _questions.sublist(start, end));
    }

    return _DisplayBlock(safeIndex, safeIndex + 1, [question]);
  }

  List<_DisplayBlock> get _displayBlocks {
    final blocks = <_DisplayBlock>[];
    var index = 0;
    while (index < _questions.length) {
      final block = _blockForIndex(index);
      blocks.add(block);
      index = block.endExclusive;
    }
    return blocks;
  }

  int get _currentBlockPosition {
    final blocks = _displayBlocks;
    final index = blocks.indexWhere(
      (block) => _currentIndex >= block.startIndex && _currentIndex < block.endExclusive,
    );
    return index < 0 ? 0 : index;
  }

  _DisplayBlock get _currentBlock => _displayBlocks[_currentBlockPosition];

  Future<void> _saveAnswerOnly(Question question, int answerId) async {
    if (_isSavingAnswer || _isFinishing) return;
    setState(() {
      _isSavingAnswer = true;
      _selectedAnswerIds[question.id] = answerId;
    });

    try {
      await _attemptRepository.saveAnswer(
        attemptId: widget.attemptId,
        questionId: question.id,
        answerId: answerId,
      );
    } finally {
      if (mounted) setState(() => _isSavingAnswer = false);
    }
  }

  Future<void> _selectAnswerAndAdvance(Question question, int answerId) async {
    if (_isSavingAnswer || _isFinishing) return;
    setState(() {
      _isSavingAnswer = true;
      _selectedAnswerIds[question.id] = answerId;
    });

    try {
      await _attemptRepository.saveAnswer(
        attemptId: widget.attemptId,
        questionId: question.id,
        answerId: answerId,
      );
      if (!mounted) return;
      await _goToNextBlockOrFinish();
    } finally {
      if (mounted) setState(() => _isSavingAnswer = false);
    }
  }

  Future<void> _goToNextBlockOrFinish() async {
    final block = _currentBlock;
    if (block.endExclusive >= _questions.length) {
      await _finishTest(auto: true);
    } else {
      setState(() => _currentIndex = block.endExclusive);
    }
  }

  void _goToNextBlock() {
    final block = _currentBlock;
    if (block.endExclusive < _questions.length) {
      setState(() => _currentIndex = block.endExclusive);
    }
  }

  void _goToPreviousBlock() {
    final block = _currentBlock;
    if (block.startIndex <= 0) return;
    final previous = _blockForIndex(block.startIndex - 1);
    setState(() => _currentIndex = previous.startIndex);
  }

  Future<void> _finishTest({bool auto = false}) async {
    if (_isFinishing) return;

    if (!auto) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Завершити тест?'),
          content: const Text(
            'Невідповідені питання будуть зараховані як 0 балів.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Скасувати'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Завершити'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    setState(() => _isFinishing = true);
    _timer?.cancel();
    await _attemptRepository.finishAttempt(widget.attemptId);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => ResultScreen(attemptId: widget.attemptId)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        await _finishTest();
        return false;
      },
      child: Scaffold(
        body: FutureBuilder<void>(
          future: _loadFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (_questions.isEmpty) {
              return const Center(child: Text('Питань у спробі немає.'));
            }

            final blocks = _displayBlocks;
            final blockPosition = _currentBlockPosition;
            final block = blocks[blockPosition];
            final question = block.questions.first;
            final matchingSetQuestions = question.type == QuestionType.matching &&
                    question.groupId != null
                ? _questions
                    .where((item) => item.groupId == question.groupId)
                    .toList(growable: false)
                : <Question>[question];
            final usesTznkNavigation =
                question.examType == ExamType.tznk && !_isMistakeReview;
            final navigationCount =
                usesTznkNavigation ? blocks.length : _questions.length;
            final currentLabel = usesTznkNavigation
                ? '${blockPosition + 1}'
                : block.titleLabel;
            final progress = usesTznkNavigation
                ? (blockPosition + 1) / blocks.length
                : block.endExclusive / _questions.length;
            final selectedNavigationIndexes = usesTznkNavigation
                ? <int>{blockPosition}
                : <int>{
                    for (var i = block.startIndex; i < block.endExclusive; i++) i,
                  };
            final answeredNavigationIndexes = usesTznkNavigation
                ? <int>{
                    for (var i = 0; i < blocks.length; i++)
                      if (blocks[i].questions.every(
                        (item) => _selectedAnswerIds.containsKey(item.id),
                      ))
                        i,
                  }
                : <int>{
                    for (var i = 0; i < _questions.length; i++)
                      if (_selectedAnswerIds.containsKey(_questions[i].id)) i,
                  };
            return Column(
              children: [
                _TestTopBar(
                  subjectTitle: _efvvSubjectTitle,
                  time: _formatTime(_remainingSeconds),
                  seconds: _remainingSeconds,
                  currentLabel: currentLabel,
                  total: navigationCount,
                  onFinish: _isFinishing ? null : () => _finishTest(),
                ),
                LinearProgressIndicator(
                  value: progress,
                  minHeight: 7,
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                    children: [
                      _QuestionNavigator(
                        count: navigationCount,
                        selectedIndexes: selectedNavigationIndexes,
                        answeredIndexes: answeredNavigationIndexes,
                        onTap: _isSavingAnswer
                            ? (_) {}
                            : (index) => setState(
                                  () => _currentIndex = usesTznkNavigation
                                      ? blocks[index].startIndex
                                      : _blockForIndex(index).startIndex,
                                ),
                      ),
                      const SizedBox(height: 16),
                      _QuestionShell(
                        question: question,
                        matchingQuestions: block.isGroupedMatching ? block.questions : const [],
                        matchingSetQuestions: matchingSetQuestions,
                        groupQuestions: block.isGroupedTask ? block.questions : const [],
                        taskNumber: usesTznkNavigation
                            ? blockPosition + 1
                            : block.startIndex + 1,
                        scoredStartNumber: block.startIndex + 1,
                        taskNumberLabel: currentLabel,
                        total: navigationCount,
                        selectedAnswerIds: _selectedAnswerIds,
                        selectedAnswerId: _selectedAnswerIds[question.id],
                        busy: _isSavingAnswer,
                        onSelect: (answerId) => _selectAnswerAndAdvance(question, answerId),
                        onMatchingSelect: _saveAnswerOnly,
                        onMatchingContinue: () { _goToNextBlockOrFinish(); },
                      ),
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: block.startIndex == 0 || _isSavingAnswer
                                ? null
                                : _goToPreviousBlock,
                            icon: const Icon(Icons.arrow_back_rounded),
                            label: const Text('Назад'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: block.endExclusive >= _questions.length || _isSavingAnswer
                                ? null
                                : _goToNextBlock,
                            icon: const Icon(Icons.arrow_forward_rounded),
                            label: const Text('Пропустити'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  String _formatTime(int seconds) {
    final minutes = seconds ~/ 60;
    final rest = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${rest.toString().padLeft(2, '0')}';
  }
}

class _DisplayBlock {
  const _DisplayBlock(this.startIndex, this.endExclusive, this.questions);

  final int startIndex;
  final int endExclusive;
  final List<Question> questions;

  bool get isGroupedTask =>
      questions.length > 1 &&
      questions.first.groupId != null &&
      questions.every((question) => question.groupId == questions.first.groupId);

  bool get isGroupedMatching =>
      isGroupedTask &&
      questions.every((question) => question.type == QuestionType.matching);

  String get titleLabel {
    if (questions.isEmpty) return '0';
    if (questions.length == 1) return '${startIndex + 1}';
    return '${startIndex + 1}–$endExclusive';
  }
}

class _TestTopBar extends StatelessWidget {
  const _TestTopBar({
    required this.subjectTitle,
    required this.time,
    required this.seconds,
    required this.currentLabel,
    required this.total,
    required this.onFinish,
  });

  final String? subjectTitle;
  final String time;
  final int seconds;
  final String currentLabel;
  final int total;
  final VoidCallback? onFinish;

  @override
  Widget build(BuildContext context) {
    final warning = seconds <= 300;
    return Container(
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 10,
        left: 16,
        right: 16,
        bottom: 14,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Theme.of(context).colorScheme.primary,
            Theme.of(context).colorScheme.secondary,
          ],
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.16),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Icon(
                  warning ? Icons.timer_off_rounded : Icons.timer_rounded,
                  color: warning ? const Color(0xFFFFD6D6) : Colors.white,
                ),
                const SizedBox(width: 8),
                Text(
                  time,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (subjectTitle != null && subjectTitle!.trim().isNotEmpty)
                  Text(
                    subjectTitle!,
                    style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis,
                  ),
                Text(
                  'Завдання $currentLabel із $total',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const GlobalAppBarActions(
            databaseImportEnabled: false,
            foregroundColor: Colors.white,
            compact: true,
          ),
          IconButton(
            tooltip: 'Завершити тест',
            onPressed: onFinish,
            color: Colors.white,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 40, height: 40),
            icon: const Icon(Icons.flag_rounded),
          ),
        ],
      ),
    );
  }
}

class _QuestionShell extends StatelessWidget {
  const _QuestionShell({
    required this.question,
    required this.matchingQuestions,
    required this.matchingSetQuestions,
    required this.groupQuestions,
    required this.taskNumber,
    required this.scoredStartNumber,
    required this.taskNumberLabel,
    required this.total,
    required this.selectedAnswerId,
    required this.selectedAnswerIds,
    required this.busy,
    required this.onSelect,
    required this.onMatchingSelect,
    required this.onMatchingContinue,
  });

  final Question question;
  final List<Question> matchingQuestions;
  final List<Question> matchingSetQuestions;
  final List<Question> groupQuestions;
  final int taskNumber;
  final int scoredStartNumber;
  final String taskNumberLabel;
  final int total;
  final int? selectedAnswerId;
  final Map<int, int> selectedAnswerIds;
  final bool busy;
  final ValueChanged<int> onSelect;
  final void Function(Question question, int answerId) onMatchingSelect;
  final VoidCallback onMatchingContinue;

  @override
  Widget build(BuildContext context) {
    final isGroupedMatching = matchingQuestions.length > 1;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Chip(
                  avatar: Icon(_iconFor(question.type), size: 18),
                  label: Text(question.type.title),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    '№ $taskNumberLabel',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            if (question.examType == ExamType.efvv &&
                (question.efvvSectionTitle != null || question.efvvTopicTitle != null)) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (question.efvvSectionTitle != null)
                    Chip(
                      avatar: const Icon(Icons.account_tree_rounded, size: 17),
                      label: Text(question.efvvSectionTitle!),
                    ),
                  if (question.efvvTopicTitle != null)
                    Chip(
                      avatar: const Icon(Icons.label_outline_rounded, size: 17),
                      label: Text(question.efvvTopicTitle!),
                    ),
                ],
              ),
            ],
            if (question.examType != ExamType.efvv &&
                question.groupTitle != null &&
                question.groupTitle!.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                question.groupTitle!,
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 19),
              ),
            ],
            const SizedBox(height: 14),
            if (question.groupVisuals.isNotEmpty) ...[
              _QuestionVisuals(visuals: question.groupVisuals),
              const SizedBox(height: 14),
            ],
            if (question.visuals.isNotEmpty) ...[
              _QuestionVisuals(visuals: question.visuals),
              const SizedBox(height: 14),
            ],
            if (isGroupedMatching)
              _MatchingGroupQuestionBody(
                questions: matchingQuestions,
                startNumber: scoredStartNumber,
                selectedAnswerIds: selectedAnswerIds,
                busy: busy,
                onSelect: onMatchingSelect,
                onContinue: onMatchingContinue,
              )
            else if (groupQuestions.length > 1)
              _GroupedChoiceQuestionBody(
                questions: groupQuestions,
                startNumber: scoredStartNumber,
                selectedAnswerIds: selectedAnswerIds,
                busy: busy,
                onSelect: onMatchingSelect,
                onContinue: onMatchingContinue,
              )
            else if (question.type == QuestionType.gap)
              _GapQuestionBody(
                question: question,
                selectedAnswerId: selectedAnswerId,
                busy: busy,
                onSelect: onSelect,
              )
            else if (question.type == QuestionType.matching)
              _MatchingSingleQuestionBody(
                question: question,
                setQuestions: matchingSetQuestions,
                questionNumber: taskNumber,
                selectedAnswerIds: selectedAnswerIds,
                busy: busy,
                onSelect: onSelect,
              )
            else
              _SingleQuestionBody(
                question: question,
                selectedAnswerId: selectedAnswerId,
                busy: busy,
                onSelect: onSelect,
              ),
          ],
        ),
      ),
    );
  }

  IconData _iconFor(QuestionType type) {
    switch (type) {
      case QuestionType.single:
        return Icons.radio_button_checked_rounded;
      case QuestionType.gap:
        return Icons.edit_note_rounded;
      case QuestionType.matching:
        return Icons.compare_arrows_rounded;
    }
  }
}

class _InstructionBanner extends StatelessWidget {
  const _InstructionBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.55),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Text(
        text,
        style: const TextStyle(fontWeight: FontWeight.w800, height: 1.35),
      ),
    );
  }
}

class _SingleQuestionBody extends StatelessWidget {
  const _SingleQuestionBody({
    required this.question,
    required this.selectedAnswerId,
    required this.busy,
    required this.onSelect,
  });

  final Question question;
  final int? selectedAnswerId;
  final bool busy;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final passage = question.examType == ExamType.efvv ? null : question.groupPassage?.trim();
    final instructions = question.groupInstructions?.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (instructions != null && instructions.isNotEmpty) ...[
          _InstructionBanner(text: instructions),
          const SizedBox(height: 14),
        ],
        if (passage != null && passage.isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
            ),
            child: Text(
              passage,
              style: const TextStyle(height: 1.4, fontSize: 15.5),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Text(
          question.text,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, height: 1.22),
        ),
        const SizedBox(height: 18),
        _AnswerList(
          question: question,
          selectedAnswerId: selectedAnswerId,
          busy: busy,
          onSelect: onSelect,
        ),
      ],
    );
  }
}

class _GapQuestionBody extends StatelessWidget {
  const _GapQuestionBody({
    required this.question,
    required this.selectedAnswerId,
    required this.busy,
    required this.onSelect,
  });

  final Question question;
  final int? selectedAnswerId;
  final bool busy;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final passage = question.groupPassage?.trim();
    final instructions = question.groupInstructions?.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (instructions != null && instructions.isNotEmpty) ...[
          _InstructionBanner(text: instructions),
          const SizedBox(height: 14),
        ],
        if (passage != null && passage.isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
            ),
            child: _PassageWithBlanks(text: passage),
          ),
          const SizedBox(height: 16),
        ],
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          ),
          child: Row(
            children: [
              const Icon(Icons.short_text_rounded),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  question.text,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Оберіть слово або фразу для пропуску:',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        _AnswerList(
          question: question,
          selectedAnswerId: selectedAnswerId,
          busy: busy,
          onSelect: onSelect,
        ),
      ],
    );
  }
}


class _GroupedChoiceQuestionBody extends StatelessWidget {
  const _GroupedChoiceQuestionBody({
    required this.questions,
    required this.startNumber,
    required this.selectedAnswerIds,
    required this.busy,
    required this.onSelect,
    required this.onContinue,
  });

  final List<Question> questions;
  final int startNumber;
  final Map<int, int> selectedAnswerIds;
  final bool busy;
  final void Function(Question question, int answerId) onSelect;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final first = questions.first;
    final passage = first.groupPassage?.trim();
    final isGap = first.type == QuestionType.gap;
    final allSelected = questions.every(
      (question) => selectedAnswerIds[question.id] != null,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (passage != null && passage.isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isGap
                  ? Theme.of(context).colorScheme.tertiaryContainer
                  : Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: isGap
                    ? Theme.of(context).colorScheme.tertiary
                    : Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: isGap
                ? _PassageWithBlanks(text: passage)
                : Text(passage, style: const TextStyle(height: 1.4, fontSize: 15.5)),
          ),
          const SizedBox(height: 16),
        ],
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.55),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          ),
          child: Text(
            (first.groupInstructions ?? '').trim().isNotEmpty
                ? first.groupInstructions!.trim()
                : isGap
                    ? (first.examType == ExamType.tznk
                        ? 'Відновіть зміст мікротексту та оберіть відповідь для кожного пропуску.'
                        : 'Оберіть відповідь для кожного пропуску, потім підтвердьте блок.')
                    : 'Усі питання нижче належать до одного тексту.',
            style: const TextStyle(fontWeight: FontWeight.w800, height: 1.35),
          ),
        ),
        const SizedBox(height: 14),
        for (var i = 0; i < questions.length; i++)
          _GroupedChoiceItemCard(
            number: startNumber + i,
            question: questions[i],
            selectedAnswerId: selectedAnswerIds[questions[i].id],
            busy: busy,
            onSelect: (answerId) => onSelect(questions[i], answerId),
          ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: allSelected && !busy ? onContinue : null,
            icon: const Icon(Icons.done_all_rounded),
            label: Text(allSelected ? 'Підтвердити блок' : 'Оберіть відповіді для всіх завдань'),
          ),
        ),
      ],
    );
  }
}

class _GroupedChoiceItemCard extends StatelessWidget {
  const _GroupedChoiceItemCard({
    required this.number,
    required this.question,
    required this.selectedAnswerId,
    required this.busy,
    required this.onSelect,
  });

  final int number;
  final Question question;
  final int? selectedAnswerId;
  final bool busy;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.shadow.withOpacity(0.08),
            blurRadius: 14,
            offset: const Offset(0, 8),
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
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Text('$number', style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  question.text,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    height: 1.25,
                  ),
                ),
              ),
            ],
          ),
          if (question.visuals.isNotEmpty) ...[
            const SizedBox(height: 12),
            _QuestionVisuals(visuals: question.visuals),
          ],
          const SizedBox(height: 12),
          _AnswerList(
            question: question,
            selectedAnswerId: selectedAnswerId,
            busy: busy,
            onSelect: onSelect,
          ),
        ],
      ),
    );
  }
}

class _MatchingSingleQuestionBody extends StatelessWidget {
  const _MatchingSingleQuestionBody({
    required this.question,
    required this.setQuestions,
    required this.questionNumber,
    required this.selectedAnswerIds,
    required this.busy,
    required this.onSelect,
  });

  final Question question;
  final List<Question> setQuestions;
  final int questionNumber;
  final Map<int, int> selectedAnswerIds;
  final bool busy;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    String? selectedLabelFor(Question item) {
      final answerId = selectedAnswerIds[item.id];
      if (answerId == null) return null;
      for (final answer in item.answers) {
        if (answer.id == answerId) return answer.label;
      }
      return null;
    }

    final unavailableLabels = <String>{
      for (final other in setQuestions)
        if (other.id != question.id && selectedLabelFor(other) != null)
          selectedLabelFor(other)!,
    };
    final selectedAnswerId = selectedAnswerIds[question.id];
    final instructions = question.groupInstructions?.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (instructions != null && instructions.isNotEmpty) ...[
          _InstructionBanner(text: instructions),
          const SizedBox(height: 14),
        ],
        _MatchingItemCard(
          number: questionNumber,
          question: question,
          options: question.answers,
          selectedAnswerId: selectedAnswerId,
          unavailableLabels: unavailableLabels,
          busy: busy,
          onChanged: onSelect,
        ),
        const SizedBox(height: 4),
        const Text(
          'Спільні варіанти A–H для завдань 1–6:',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        for (final answer in question.answers)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: unavailableLabels.contains(answer.label)
                  ? Theme.of(context).colorScheme.surfaceContainerHighest
                  : Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
            ),
            child: Row(
              children: [
                _LetterBadge(label: answer.label),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    answer.text,
                    style: TextStyle(
                      height: 1.25,
                      color: unavailableLabels.contains(answer.label)
                          ? Theme.of(context).colorScheme.onSurfaceVariant
                          : Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _MatchingGroupQuestionBody extends StatelessWidget {
  const _MatchingGroupQuestionBody({
    required this.questions,
    required this.startNumber,
    required this.selectedAnswerIds,
    required this.busy,
    required this.onSelect,
    required this.onContinue,
    this.autoContinueWhenSingle = false,
  });

  final List<Question> questions;
  final int startNumber;
  final Map<int, int> selectedAnswerIds;
  final bool busy;
  final void Function(Question question, int answerId) onSelect;
  final VoidCallback onContinue;
  final bool autoContinueWhenSingle;

  @override
  Widget build(BuildContext context) {
    final passage = questions.first.groupPassage?.trim();
    final options = questions.first.answers;
    String? selectedLabelFor(Question question) {
      final answerId = selectedAnswerIds[question.id];
      if (answerId == null) return null;
      for (final answer in question.answers) {
        if (answer.id == answerId) return answer.label;
      }
      return null;
    }

    final selectedLabels = <String>{
      for (final question in questions)
        if (selectedLabelFor(question) != null) selectedLabelFor(question)!,
    };
    final allSelected = questions.every(
      (question) => selectedAnswerIds[question.id] != null,
    );
    final allUnique = selectedLabels.length == questions.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (passage != null && passage.isNotEmpty) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.tertiaryContainer,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Theme.of(context).colorScheme.tertiary),
            ),
            child: Text(passage, style: const TextStyle(height: 1.35)),
          ),
          const SizedBox(height: 16),
        ],
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.55),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          ),
          child: Text(
            questions.length > 1
                ? 'Для кожного пункту оберіть окрему букву відповіді. Одну букву не можна використати двічі; два варіанти залишаються зайвими.'
                : 'Оберіть правильну букву відповіді.',
            style: const TextStyle(fontWeight: FontWeight.w800, height: 1.35),
          ),
        ),
        const SizedBox(height: 14),
        for (var i = 0; i < questions.length; i++)
          _MatchingItemCard(
            number: startNumber + i,
            question: questions[i],
            options: questions[i].answers,
            selectedAnswerId: selectedAnswerIds[questions[i].id],
            unavailableLabels: {
              for (final other in questions)
                if (other.id != questions[i].id &&
                    selectedLabelFor(other) != null)
                  selectedLabelFor(other)!,
            },
            busy: busy,
            onChanged: (answerId) => onSelect(questions[i], answerId),
          ),
        if (!autoContinueWhenSingle) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: allSelected && allUnique && !busy ? onContinue : null,
              icon: const Icon(Icons.done_all_rounded),
              label: Text(allSelected ? 'Підтвердити відповідності' : 'Оберіть відповіді для всіх пунктів'),
            ),
          ),
        ],
        const SizedBox(height: 16),
        const Text(
          'Варіанти відповідей:',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        for (final answer in options)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
            ),
            child: Row(
              children: [
                _LetterBadge(label: answer.label),
                const SizedBox(width: 10),
                Expanded(child: Text(answer.text, style: const TextStyle(height: 1.25))),
              ],
            ),
          ),
      ],
    );
  }
}

class _MatchingItemCard extends StatelessWidget {
  const _MatchingItemCard({
    required this.number,
    required this.question,
    required this.options,
    required this.selectedAnswerId,
    required this.unavailableLabels,
    required this.busy,
    required this.onChanged,
  });

  final int number;
  final Question question;
  final List<AnswerOption> options;
  final int? selectedAnswerId;
  final Set<String> unavailableLabels;
  final bool busy;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.shadow.withOpacity(0.08),
            blurRadius: 14,
            offset: const Offset(0, 8),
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
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Text('$number', style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
              const SizedBox(width: 10),
              Expanded(child: _MatchingPromptText(text: question.text)),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            value: selectedAnswerId,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Буква відповіді для пункту $number',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
            hint: const Text('Оберіть A–H'),
            items: [
              for (final answer in options)
                DropdownMenuItem<int>(
                  value: answer.id,
                  enabled: !unavailableLabels.contains(answer.label),
                  child: Opacity(
                    opacity: unavailableLabels.contains(answer.label) ? 0.38 : 1,
                    child: Row(
                      children: [
                        _LetterBadge(label: answer.label, small: true),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            answer.text,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
            onChanged: busy ? null : (value) {
              if (value != null) onChanged(value);
            },
          ),
        ],
      ),
    );
  }
}

class _MatchingPromptText extends StatelessWidget {
  const _MatchingPromptText({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final normalized = text.trim();
    final lineBreak = normalized.indexOf('\n');
    if (lineBreak <= 0 || lineBreak >= normalized.length - 1) {
      return Text(
        normalized,
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          height: 1.35,
        ),
      );
    }
    final title = normalized.substring(0, lineBreak).trim();
    final body = normalized.substring(lineBreak + 1).trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w900,
            height: 1.25,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          body,
          style: const TextStyle(fontSize: 16, height: 1.42),
        ),
      ],
    );
  }
}

class _LetterBadge extends StatelessWidget {
  const _LetterBadge({required this.label, this.small = false});

  final String label;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final size = small ? 30.0 : 36.0;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        shape: BoxShape.circle,
      ),
      child: Text(label, style: const TextStyle(fontWeight: FontWeight.w900)),
    );
  }
}

class _PassageWithBlanks extends StatelessWidget {
  const _PassageWithBlanks({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final regex = RegExp(r'(\{\{[^}]+\}\}|___+)');
    final spans = <InlineSpan>[];
    var cursor = 0;
    final matches = regex.allMatches(text).toList();

    for (final match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      final raw = match.group(0)!;
      final label = raw.startsWith('{{') ? raw.replaceAll('{', '').replaceAll('}', '') : 'пропуск';
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
            ),
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return RichText(
      text: TextSpan(
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurface,
          fontSize: 16,
          height: 1.45,
        ),
        children: spans.isEmpty ? [TextSpan(text: text)] : spans,
      ),
    );
  }
}


class _QuestionVisuals extends StatelessWidget {
  const _QuestionVisuals({required this.visuals});

  final List<QuestionVisual> visuals;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final visual in visuals) ...[
          QuestionVisualCardView(visual: visual),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _AnswerList extends StatelessWidget {
  const _AnswerList({
    required this.question,
    required this.selectedAnswerId,
    required this.busy,
    required this.onSelect,
    this.compactLabel,
  });

  final Question question;
  final int? selectedAnswerId;
  final bool busy;
  final ValueChanged<int> onSelect;
  final String? compactLabel;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final entry in question.answers.asMap().entries)
          _AnswerTile(
            label: answerDisplayLabel(entry.key),
            text: entry.value.text,
            visuals: entry.value.visuals,
            selected: selectedAnswerId == entry.value.id,
            enabled: !busy,
            compactLabel: compactLabel,
            onTap: () => onSelect(entry.value.id),
          ),
      ],
    );
  }
}

class _QuestionNavigator extends StatelessWidget {
  const _QuestionNavigator({
    required this.count,
    required this.selectedIndexes,
    required this.answeredIndexes,
    required this.onTap,
  });

  final int count;
  final Set<int> selectedIndexes;
  final Set<int> answeredIndexes;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 50,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: count,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final selected = selectedIndexes.contains(index);
          final answered = answeredIndexes.contains(index);
          return InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => onTap(index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 50,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected
                    ? Theme.of(context).colorScheme.primary
                    : answered
                        ? Theme.of(context).colorScheme.primaryContainer
                        : Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: selected
                      ? Theme.of(context).colorScheme.primary
                      : answered
                          ? Theme.of(context).colorScheme.primary.withOpacity(0.35)
                          : Theme.of(context).colorScheme.outlineVariant,
                ),
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: Theme.of(context).colorScheme.primary.withOpacity(0.22),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ]
                    : null,
              ),
              child: Text(
                '${index + 1}',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  color: selected
                      ? Theme.of(context).colorScheme.onPrimary
                      : Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _AnswerTile extends StatelessWidget {
  const _AnswerTile({
    required this.label,
    required this.text,
    required this.visuals,
    required this.selected,
    required this.enabled,
    required this.onTap,
    this.compactLabel,
  });

  final String label;
  final String text;
  final List<QuestionVisual> visuals;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;
  final String? compactLabel;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: enabled ? onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected
                ? Theme.of(context).colorScheme.primaryContainer
                : Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.outlineVariant,
              width: selected ? 2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Theme.of(context).colorScheme.shadow.withOpacity(0.08),
                blurRadius: 14,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    color: selected
                      ? Theme.of(context).colorScheme.onPrimary
                      : Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (compactLabel != null)
                      Text(
                        '$compactLabel ',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    if (text.trim().isNotEmpty)
                      Text(text, style: const TextStyle(fontSize: 16, height: 1.25)),
                    if (visuals.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      for (final visual in visuals) ...[
                        QuestionVisualCardView(visual: visual),
                        const SizedBox(height: 6),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.touch_app_rounded,
                color: Theme.of(context).colorScheme.outline,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
