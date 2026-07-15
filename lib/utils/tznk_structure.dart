import 'package:mentorix/utils/question_type.dart';

class TznkStructure {
  const TznkStructure._();

  static const int navigationTaskCount = 27;
  static const int scoredItemCount = 33;
  static const int durationMinutes = 75;

  static const String componentVerbal = 'verbal_communicative';
  static const String componentLogical = 'logical_analytical';

  static const String presentationGroupedSubquestions = 'grouped_subquestions';
  static const String presentationSingleQuestion = 'single_question';

  static const String gapMicrotext1 = 'tznk_gap_microtext_1';
  static const String gapMicrotext2 = 'tznk_gap_microtext_2';
  static const String gapMicrotext3 = 'tznk_gap_microtext_3';
  static const String gapMicrotext4 = 'tznk_gap_microtext_4';
  static const String pairTexts = 'tznk_pair_texts';
  static const String logicMicrotext = 'tznk_logic_microtext';
  static const String situationOrdering = 'tznk_situation_ordering';
  static const String situationCombinatorics = 'tznk_situation_combinatorics';
  static const String situationChart = 'tznk_situation_chart';

  static const List<TznkTaskQuota> quotas = [
    TznkTaskQuota(
      taskKind: gapMicrotext1,
      component: componentVerbal,
      type: QuestionType.gap,
      groupCount: 1,
      scoredItemsPerGroup: 1,
      navigationTasksPerGroup: 1,
      presentationMode: presentationGroupedSubquestions,
      title: 'Завдання 1 / мікротекст з одним пропуском',
    ),
    TznkTaskQuota(
      taskKind: gapMicrotext2,
      component: componentVerbal,
      type: QuestionType.gap,
      groupCount: 1,
      scoredItemsPerGroup: 2,
      navigationTasksPerGroup: 1,
      presentationMode: presentationGroupedSubquestions,
      title: 'Завдання 2 / мікротекст із двома пропусками',
    ),
    TznkTaskQuota(
      taskKind: gapMicrotext3,
      component: componentVerbal,
      type: QuestionType.gap,
      groupCount: 1,
      scoredItemsPerGroup: 3,
      navigationTasksPerGroup: 1,
      presentationMode: presentationGroupedSubquestions,
      title: 'Завдання 3 / мікротекст із трьома пропусками',
    ),
    TznkTaskQuota(
      taskKind: gapMicrotext4,
      component: componentVerbal,
      type: QuestionType.gap,
      groupCount: 1,
      scoredItemsPerGroup: 4,
      navigationTasksPerGroup: 1,
      presentationMode: presentationGroupedSubquestions,
      title: 'Завдання 4 / мікротекст із чотирма пропусками',
    ),
    TznkTaskQuota(
      taskKind: pairTexts,
      component: componentVerbal,
      type: QuestionType.single,
      groupCount: 1,
      scoredItemsPerGroup: 8,
      navigationTasksPerGroup: 8,
      presentationMode: presentationSingleQuestion,
      title: 'Завдання 5–12 / пара текстів',
    ),
    TznkTaskQuota(
      taskKind: logicMicrotext,
      component: componentLogical,
      type: QuestionType.single,
      groupCount: 6,
      scoredItemsPerGroup: 1,
      navigationTasksPerGroup: 1,
      presentationMode: presentationSingleQuestion,
      title: 'Завдання 13–18 / логічні мікротексти',
    ),
    TznkTaskQuota(
      taskKind: situationOrdering,
      component: componentLogical,
      type: QuestionType.single,
      groupCount: 1,
      scoredItemsPerGroup: 3,
      navigationTasksPerGroup: 3,
      presentationMode: presentationSingleQuestion,
      title: 'Завдання 19–21 / ситуація з упорядкуванням',
    ),
    TznkTaskQuota(
      taskKind: situationCombinatorics,
      component: componentLogical,
      type: QuestionType.single,
      groupCount: 1,
      scoredItemsPerGroup: 3,
      navigationTasksPerGroup: 3,
      presentationMode: presentationSingleQuestion,
      title: 'Завдання 22–24 / комбінаторна ситуація',
    ),
    TznkTaskQuota(
      taskKind: situationChart,
      component: componentLogical,
      type: QuestionType.single,
      groupCount: 1,
      scoredItemsPerGroup: 3,
      navigationTasksPerGroup: 3,
      presentationMode: presentationSingleQuestion,
      title: 'Завдання 25–27 / ситуація з таблицею, графіком або діаграмою',
    ),
  ];

  static int get quotaNavigationTaskCount => quotas.fold<int>(
        0,
        (total, quota) => total + quota.navigationTaskCount,
      );

  static int get quotaScoredItemCount => quotas.fold<int>(
        0,
        (total, quota) => total + quota.scoredItemCount,
      );

  static bool get hasValidOfficialTotals =>
      quotaNavigationTaskCount == navigationTaskCount &&
      quotaScoredItemCount == scoredItemCount;

  static String inferComponent(String taskKind) {
    switch (taskKind.trim()) {
      case gapMicrotext1:
      case gapMicrotext2:
      case gapMicrotext3:
      case gapMicrotext4:
      case pairTexts:
        return componentVerbal;
      case logicMicrotext:
      case situationOrdering:
      case situationCombinatorics:
      case situationChart:
        return componentLogical;
      default:
        return '';
    }
  }

  static String inferPresentationMode(String taskKind) {
    switch (taskKind.trim()) {
      case gapMicrotext1:
      case gapMicrotext2:
      case gapMicrotext3:
      case gapMicrotext4:
        return presentationGroupedSubquestions;
      default:
        return presentationSingleQuestion;
    }
  }

  static String defaultInstruction(String taskKind) {
    switch (taskKind.trim()) {
      case gapMicrotext1:
      case gapMicrotext2:
      case gapMicrotext3:
      case gapMicrotext4:
        return 'Відновіть зміст мікротексту, добираючи для кожного пропуску правильний варіант.';
      case pairTexts:
        return 'Відповідайте, спираючись лише на інформацію з текстів А та Б.';
      case logicMicrotext:
        return 'Виходьте з позиції здорового глузду та спирайтеся лише на наведені умови.';
      case situationOrdering:
      case situationCombinatorics:
      case situationChart:
        return 'Ознайомтеся з описом ситуації та виконайте пов’язані з нею завдання.';
      default:
        return '';
    }
  }
}

class TznkTaskQuota {
  const TznkTaskQuota({
    required this.taskKind,
    required this.component,
    required this.type,
    required this.groupCount,
    required this.scoredItemsPerGroup,
    required this.navigationTasksPerGroup,
    required this.presentationMode,
    required this.title,
  });

  final String taskKind;
  final String component;
  final QuestionType type;
  final int groupCount;
  final int scoredItemsPerGroup;
  final int navigationTasksPerGroup;
  final String presentationMode;
  final String title;

  int get scoredItemCount => groupCount * scoredItemsPerGroup;
  int get navigationTaskCount => groupCount * navigationTasksPerGroup;
}
