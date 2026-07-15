import 'dart:math';

import 'package:mentorix/utils/evi_structure.dart';
import 'package:mentorix/utils/efvv_structure.dart';
import 'package:mentorix/utils/exam_config.dart';
import 'package:mentorix/utils/question_type.dart';
import 'package:mentorix/utils/tznk_structure.dart';
import 'package:mentorix/models/attempt.dart';
import 'package:mentorix/models/question.dart';
import 'package:mentorix/repos/attempt_repository.dart';
import 'package:mentorix/repos/question_repository.dart';

class TestBuilder {
  TestBuilder({
    QuestionRepository? questionRepository,
    AttemptRepository? attemptRepository,
  })  : _questionRepository = questionRepository ?? QuestionRepository(),
        _attemptRepository = attemptRepository ?? AttemptRepository();

  final QuestionRepository _questionRepository;
  final AttemptRepository _attemptRepository;

  static const task1Matching = EviStructure.readingMatching;
  static const task2Reading = EviStructure.readingSingle;
  static const task3UseOfEnglish = EviStructure.languageUseLexis;
  static const task4UseOfEnglish = EviStructure.languageUseGrammar;

  static const tznkGapMicrotext1 = TznkStructure.gapMicrotext1;
  static const tznkGapMicrotext2 = TznkStructure.gapMicrotext2;
  static const tznkGapMicrotext3 = TznkStructure.gapMicrotext3;
  static const tznkGapMicrotext4 = TznkStructure.gapMicrotext4;
  static const tznkPairTexts = TznkStructure.pairTexts;
  static const tznkLogicMicrotext = TznkStructure.logicMicrotext;
  static const tznkSituationOrdering = TznkStructure.situationOrdering;
  static const tznkSituationCombinatorics = TznkStructure.situationCombinatorics;
  static const tznkSituationChart = TznkStructure.situationChart;

  Future<int> buildOfficialAttempt(
    ExamType examType, {
    String? languageCode,
  }) async {
    if (examType == ExamType.evi) {
      return _buildOfficialEviAttempt(languageCode);
    }
    if (examType == ExamType.tznk) {
      return _buildOfficialTznkAttempt();
    }
    if (examType == ExamType.efvv) {
      throw const MentorixTestBuildException(
        'Для ЄФВВ спочатку виберіть предметний тест.',
      );
    }

    final rule = ExamRules.of(examType);
    final selectedQuestions = <Question>[];

    if (rule.microtextGroupCount > 0) {
      final groupIds = await _questionRepository.getRandomGroupIds(
        examType: examType,
        type: QuestionType.gap,
        count: rule.microtextGroupCount,
      );
      if (groupIds.length < rule.microtextGroupCount) {
        throw MentorixTestBuildException(
          'Недостатньо завдань. Виконати тестування неможливо. '
          'Для ${examType.shortTitle} потрібно ${rule.microtextGroupCount} мікротексти, '
          'а в базі доступно ${groupIds.length}.',
        );
      }
      selectedQuestions.addAll(await _questionRepository.getQuestionsByGroupIds(groupIds));
    }

    if (rule.singleCount > 0) {
      selectedQuestions.addAll(await _requireQuestions(
        examType: examType,
        type: QuestionType.single,
        count: rule.singleCount,
      ));
    }

    if (rule.matchingCount > 0) {
      selectedQuestions.addAll(await _requireQuestions(
        examType: examType,
        type: QuestionType.matching,
        count: rule.matchingCount,
      ));
    }

    if (rule.gapCount > 0) {
      selectedQuestions.addAll(await _requireQuestions(
        examType: examType,
        type: QuestionType.gap,
        count: rule.gapCount,
      ));
    }

    return _createAttempt(examType, selectedQuestions);
  }

  Future<int> _buildOfficialEviAttempt(String? languageCode) async {
    final language = EviLanguage.tryFromCode(languageCode);
    if (language == null) {
      throw const MentorixTestBuildException(
        'Перед початком ЄВІ потрібно вибрати доступну іноземну мову.',
      );
    }
    if (!EviStructure.hasValidOfficialTotals) {
      throw const MentorixTestBuildException(
        'Внутрішня конфігурація ЄВІ пошкоджена: квоти не дають 30 завдань.',
      );
    }

    final selectedQuestions = <Question>[];
    for (final quota in EviStructure.quotas) {
      final taskQuestions = await _requireTaskGroup(
        examType: ExamType.evi,
        languageCode: language.code,
        type: quota.type,
        taskKind: quota.taskKind,
        groupCount: 1,
        questionCountPerGroup: quota.scoredItems,
        title: quota.title,
        requireExactQuestionCount: true,
      );
      _validateEviTaskSet(
        language: language,
        quota: quota,
        questions: taskQuestions,
      );
      selectedQuestions.addAll(taskQuestions);
    }

    if (selectedQuestions.length != EviStructure.scoredItemCount) {
      throw MentorixTestBuildException(
        'Некоректна структура ЄВІ (${language.titleUk}). Очікується '
        '${EviStructure.scoredItemCount} завдань: 6 + 5 + 10 + 9. '
        'Зараз сформовано ${selectedQuestions.length}.',
      );
    }

    return _createAttempt(
      ExamType.evi,
      selectedQuestions,
      languageCode: language.code,
    );
  }

  void _validateEviTaskSet({
    required EviLanguage language,
    required EviTaskQuota quota,
    required List<Question> questions,
  }) {
    if (questions.length != quota.scoredItems || questions.isEmpty) {
      throw MentorixTestBuildException(
        'Комплект «${quota.title}» для мови «${language.titleUk}» має '
        '${questions.length} завдань замість ${quota.scoredItems}.',
      );
    }

    final groupId = questions.first.groupId;
    final expectedPositions = List<int>.generate(quota.scoredItems, (index) => index);
    final actualPositions = questions.map((question) => question.positionInGroup).toList();
    final structurallyValid = groupId != null &&
        questions.every(
          (question) =>
              question.examType == ExamType.evi &&
              question.groupId == groupId &&
              question.languageCode == language.code &&
              question.type == quota.type &&
              EviStructure.normalizeTaskKind(question.groupTaskKind) == quota.taskKind &&
              question.groupPresentationMode ==
                  EviStructure.presentationModeForTaskKind(quota.taskKind) &&
              question.answers.where((answer) => answer.isCorrect).length == 1,
        ) &&
        _sameIntList(actualPositions, expectedPositions);
    if (!structurallyValid) {
      throw MentorixTestBuildException(
        'Комплект «${quota.title}» для мови «${language.titleUk}» має '
        'пошкоджену нумерацію, тип, мову, режим показу, групу або ключ відповідей.',
      );
    }

    if (quota.taskKind == EviStructure.readingMatching) {
      const expectedLabels = <String>['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H'];
      final firstOptions = {
        for (final answer in questions.first.answers) answer.label: answer.text,
      };
      final correctLabels = <String>{};
      for (final question in questions) {
        final options = {for (final answer in question.answers) answer.label: answer.text};
        final labels = options.keys.toList()..sort();
        if (!_sameStringList(labels, expectedLabels) ||
            !_sameStringMap(options, firstOptions)) {
          throw MentorixTestBuildException(
            'Комплект відповідностей «${language.titleUk}» повинен мати '
            'однакові варіанти A–H у всіх шести пунктах.',
          );
        }
        correctLabels.add(question.correctAnswer!.label);
      }
      if (correctLabels.length != questions.length) {
        throw MentorixTestBuildException(
          'У комплекті відповідностей «${language.titleUk}» правильні '
          'букви не повинні повторюватися.',
        );
      }
    } else if (questions.any((question) => question.answers.length != 4)) {
      throw MentorixTestBuildException(
        'Комплект «${quota.title}» для мови «${language.titleUk}» повинен '
        'мати по чотири варіанти відповіді для кожного завдання.',
      );
    }
  }

  bool _sameIntList(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  bool _sameStringList(List<String> left, List<String> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  bool _sameStringMap(Map<String, String> left, Map<String, String> right) {
    if (left.length != right.length) return false;
    for (final entry in left.entries) {
      if (right[entry.key] != entry.value) return false;
    }
    return true;
  }

  Future<int> _buildOfficialTznkAttempt() async {
    if (!TznkStructure.hasValidOfficialTotals) {
      throw const MentorixTestBuildException(
        'Внутрішня конфігурація ТЗНК пошкоджена: квоти не дають 27 завдань і 33 відповіді.',
      );
    }

    final selectedQuestions = <Question>[];

    for (final quota in TznkStructure.quotas) {
      final questions = quota.taskKind == TznkStructure.situationChart
          ? await _requireTaskGroupWithKeywordFallback(
              examType: ExamType.tznk,
              type: quota.type,
              taskKind: quota.taskKind,
              groupCount: quota.groupCount,
              questionCountPerGroup: quota.scoredItemsPerGroup,
              title: quota.title,
              fallbackKeywords: const ['таблиц', 'діаграм', 'графік', 'даних'],
            )
          : await _requireTaskGroup(
              examType: ExamType.tznk,
              type: quota.type,
              taskKind: quota.taskKind,
              groupCount: quota.groupCount,
              questionCountPerGroup: quota.scoredItemsPerGroup,
              title: quota.title,
            );
      selectedQuestions.addAll(questions);
    }

    if (selectedQuestions.length != TznkStructure.scoredItemCount) {
      throw MentorixTestBuildException(
        'Некоректна структура ТЗНК. Очікується '
        '${TznkStructure.navigationTaskCount} завдань у навігації та '
        '${TznkStructure.scoredItemCount} оцінювані відповіді. '
        'Зараз сформовано ${selectedQuestions.length} відповідей.',
      );
    }

    return _createAttempt(ExamType.tznk, selectedQuestions);
  }

  Future<List<Question>> _requireTaskGroup({
    required ExamType examType,
    required QuestionType type,
    required String taskKind,
    required int groupCount,
    required int questionCountPerGroup,
    required String title,
    String? languageCode,
    bool requireExactQuestionCount = false,
  }) async {
    final groupIds = await _questionRepository.getRandomGroupIdsWithAtLeastQuestions(
      examType: examType,
      type: type,
      taskKind: taskKind,
      minQuestions: questionCountPerGroup,
      count: groupCount,
      languageCode: languageCode,
      exactQuestionCount: requireExactQuestionCount,
    );

    if (groupIds.length < groupCount) {
      throw MentorixTestBuildException(
        'Недостатньо завдань. Виконати тестування неможливо. '
        'Потрібно $groupCount груп(и) для $title, де в кожній мінімум '
        '$questionCountPerGroup підзавдань. У базі знайдено ${groupIds.length}.',
      );
    }

    final result = <Question>[];
    for (final groupId in groupIds) {
      final groupQuestions = await _questionRepository.getQuestionsByGroupId(groupId);
      final hasInvalidCount = requireExactQuestionCount
          ? groupQuestions.length != questionCountPerGroup
          : groupQuestions.length < questionCountPerGroup;
      if (hasInvalidCount) {
        final countRule = requireExactQuestionCount ? 'рівно' : 'мінімум';
        throw MentorixTestBuildException(
          'Група $title має ${groupQuestions.length} підзавдань, '
          'а потрібно $countRule $questionCountPerGroup.',
        );
      }
      result.addAll(
        requireExactQuestionCount
            ? groupQuestions
            : groupQuestions.take(questionCountPerGroup),
      );
    }
    return result;
  }


  Future<List<Question>> _requireTaskGroupWithKeywordFallback({
    required ExamType examType,
    required QuestionType type,
    required String taskKind,
    required int groupCount,
    required int questionCountPerGroup,
    required String title,
    required List<String> fallbackKeywords,
  }) async {
    var groupIds = await _questionRepository.getRandomGroupIdsWithAtLeastQuestions(
      examType: examType,
      type: type,
      taskKind: taskKind,
      minQuestions: questionCountPerGroup,
      count: groupCount,
    );

    if (groupIds.length < groupCount) {
      groupIds = await _questionRepository.getRandomGroupIdsByTextKeywords(
        examType: examType,
        type: type,
        keywords: fallbackKeywords,
        minQuestions: questionCountPerGroup,
        count: groupCount,
      );
    }

    if (groupIds.length < groupCount) {
      throw MentorixTestBuildException(
        'Недостатньо завдань. Виконати тестування неможливо. '
        'Потрібно $groupCount груп(и) для $title, де в кожній мінімум '
        '$questionCountPerGroup підзавдань. У базі знайдено ${groupIds.length}.',
      );
    }

    final result = <Question>[];
    for (final groupId in groupIds) {
      final groupQuestions = await _questionRepository.getQuestionsByGroupId(groupId);
      if (groupQuestions.length < questionCountPerGroup) {
        throw MentorixTestBuildException(
          'Група $title має лише ${groupQuestions.length} підзавдань, '
          'а потрібно $questionCountPerGroup.',
        );
      }
      result.addAll(groupQuestions.take(questionCountPerGroup));
    }
    return result;
  }


  Future<int> buildOfficialEfvvAttempt(int subjectId) async {
    final subject = await _questionRepository.getEfvvSubject(subjectId);
    if (subject == null) {
      throw const MentorixTestBuildException(
        'У базі немає активного банку для цього предмета ЄФВВ.',
      );
    }
    if (!subject.canBuildOfficial) {
      throw MentorixTestBuildException(
        'Банк «${subject.title}» не містить повного офіційного комплекту. '
        'Доступно ${subject.availableQuestions} валідних питань.',
      );
    }
    final blueprint = subject.blueprint;
    if (blueprint == null) {
      throw MentorixTestBuildException(
        'Для предмета «${subject.title}» не знайдено blueprint ${subject.blueprintVersion}.',
      );
    }

    final selected = <Question>[];
    if (blueprint.usesWeightRanges) {
      final sectionIds = await _questionRepository.getEfvvSectionIdsByCode(subjectId);
      final quotas = blueprint.allocateQuestionCounts();
      for (final entry in quotas.entries) {
        final sectionId = sectionIds[entry.key];
        if (sectionId == null) {
          throw MentorixTestBuildException(
            'У БД відсутній розділ ${entry.key} для «${subject.title}».',
          );
        }
        final questions = await _questionRepository.getValidEfvvQuestions(
          subjectId: subjectId,
          sectionId: sectionId,
          count: entry.value,
        );
        if (questions.length != entry.value) {
          final section = blueprint.sections.firstWhere((item) => item.code == entry.key);
          throw MentorixTestBuildException(
            'Недостатньо питань у розділі «${section.title}»: '
            'потрібно ${entry.value}, доступно ${questions.length}.',
          );
        }
        selected.addAll(questions);
      }
    } else {
      final topicIds = await _questionRepository.getEfvvTopicIds(subjectId);
      if (topicIds.isEmpty) {
        throw MentorixTestBuildException(
          'Для «${subject.title}» не заповнено деталізовані теми програми.',
        );
      }
      for (final topicId in topicIds) {
        final question = await _questionRepository.getValidEfvvQuestions(
          subjectId: subjectId,
          topicId: topicId,
          count: 1,
        );
        if (question.isEmpty) {
          throw MentorixTestBuildException(
            'Для «${subject.title}» бракує питань хоча б в одній темі програми.',
          );
        }
        selected.add(question.first);
      }
      final all = await _questionRepository.getValidEfvvQuestions(subjectId: subjectId);
      final selectedIds = selected.map((question) => question.id).toSet();
      for (final question in all) {
        if (selected.length >= blueprint.questionCount) break;
        if (selectedIds.add(question.id)) selected.add(question);
      }
    }

    _validateEfvvSet(
      subject: subject.title,
      subjectId: subject.id,
      questions: selected,
      expected: blueprint.questionCount,
    );
    selected.shuffle(Random());
    return _createAttempt(
      ExamType.efvv,
      selected,
      efvvSubjectId: subject.id,
      blueprintVersion: subject.blueprintVersion,
      durationSeconds: subject.durationSeconds,
    );
  }

  Future<int> buildTrainingEfvvAttempt(
    int subjectId, {
    int preferredCount = 50,
  }) async {
    final subject = await _questionRepository.getEfvvSubject(subjectId);
    if (subject == null) {
      throw const MentorixTestBuildException('Для предмета немає доступних питань.');
    }
    final count = min(preferredCount, subject.availableQuestions).clamp(1, 140).toInt();
    final questions = await _questionRepository.getValidEfvvQuestions(
      subjectId: subjectId,
      count: count,
    );
    _validateEfvvSet(
      subject: subject.title,
      subjectId: subject.id,
      questions: questions,
      expected: count,
    );
    return _createAttempt(
      ExamType.efvv,
      questions,
      mode: AttemptMode.training,
      efvvSubjectId: subject.id,
      blueprintVersion: subject.blueprintVersion,
      durationSeconds: subject.durationSeconds,
    );
  }

  void _validateEfvvSet({
    required String subject,
    required int subjectId,
    required List<Question> questions,
    required int expected,
  }) {
    if (questions.length != expected) {
      throw MentorixTestBuildException(
        'Тест «$subject» має ${questions.length} завдань замість $expected.',
      );
    }
    final ids = questions.map((question) => question.id).toSet();
    if (ids.length != questions.length) {
      throw MentorixTestBuildException('У тесті «$subject» виявлено дублікати.');
    }
    for (final question in questions) {
      if (!question.isActive ||
          question.answers.length != 4 ||
          question.answers.where((answer) => answer.isCorrect).length != 1 ||
          question.efvvSubjectId != subjectId ||
          question.efvvSectionId == null ||
          question.efvvTopicId == null) {
        throw MentorixTestBuildException(
          'Питання ${question.id} у «$subject» не відповідає структурі ЄФВВ.',
        );
      }
    }
  }

  Future<int> buildWrongOnlyAttempt(
    ExamType examType, {
    String? languageCode,
    int? efvvSubjectId,
  }) async {
    if (examType == ExamType.efvv && efvvSubjectId == null) {
      throw const MentorixTestBuildException(
        'Для повторення помилок ЄФВВ потрібно вибрати конкретний предмет.',
      );
    }
    final efvvSubject = efvvSubjectId == null
        ? null
        : await _questionRepository.getEfvvSubject(efvvSubjectId);
    final wrongIds = await _questionRepository.getUnresolvedMistakeQuestionIds(
      examType,
      recentAttemptLimit: 10,
      maxQuestions: 100,
      languageCode: languageCode,
      efvvSubjectId: efvvSubjectId,
    );
    if (wrongIds.isEmpty) {
      throw MentorixTestBuildException(
        'За останні 10 завершених тестів немає невиправлених помилок.',
      );
    }

    wrongIds.shuffle(Random());
    final questions = await _questionRepository.getQuestionsByIds(wrongIds);
    if (examType == ExamType.efvv &&
        questions.any((question) => question.efvvSubjectId != efvvSubjectId)) {
      throw const MentorixTestBuildException(
        'Історія помилок містить питання іншого предмета ЄФВВ.',
      );
    }
    return _createAttempt(
      examType,
      questions,
      mode: AttemptMode.mistakeReview,
      languageCode: languageCode,
      efvvSubjectId: efvvSubjectId,
      blueprintVersion: efvvSubject?.blueprintVersion,
      durationSeconds: efvvSubject?.durationSeconds,
    );
  }


  Future<List<Question>> _requireQuestions({
    required ExamType examType,
    required QuestionType type,
    required int count,
  }) async {
    final questions = await _questionRepository.getRandomQuestions(
      examType: examType,
      type: type,
      count: count,
    );
    if (questions.length < count) {
      throw MentorixTestBuildException(
        'Недостатньо завдань. Виконати тестування неможливо. '
        'Для ${examType.shortTitle} потрібно $count завдань типу "${type.title}", '
        'а в базі доступно ${questions.length}.',
      );
    }
    return questions;
  }

  Future<int> _createAttempt(
    ExamType examType,
    List<Question> questions, {
    AttemptMode mode = AttemptMode.official,
    String? languageCode,
    int? efvvSubjectId,
    String? blueprintVersion,
    int? durationSeconds,
  }) async {
    final uniqueQuestions = <int, Question>{};
    for (final question in questions) {
      uniqueQuestions.putIfAbsent(question.id, () => question);
    }

    if (uniqueQuestions.length != questions.length) {
      throw MentorixTestBuildException(
        'У тест потрапили повторювані завдання. Тестування не створено.',
      );
    }
    if (uniqueQuestions.isEmpty) {
      throw MentorixTestBuildException(
        'Недостатньо завдань. Виконати тестування неможливо.',
      );
    }

    final attemptId = await _attemptRepository.createAttempt(
      examType: examType,
      durationSeconds: durationSeconds ?? examType.durationMinutes * 60,
      mode: mode,
      languageCode: languageCode,
      efvvSubjectId: efvvSubjectId,
      blueprintVersion: blueprintVersion,
    );
    await _attemptRepository.setAttemptQuestions(
      attemptId,
      questions.map((question) => question.id).toList(),
    );
    return attemptId;
  }
}

class MentorixTestBuildException implements Exception {
  const MentorixTestBuildException(this.message);

  final String message;

  @override
  String toString() => message;
}
