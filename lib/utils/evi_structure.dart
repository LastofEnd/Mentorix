import 'package:mentorix/utils/question_type.dart';

enum EviLanguage {
  english('en', 'Англійська', 'English'),
  german('de', 'Німецька', 'Deutsch'),
  french('fr', 'Французька', 'Français'),
  spanish('es', 'Іспанська', 'Español');

  const EviLanguage(this.code, this.titleUk, this.nativeTitle);

  final String code;
  final String titleUk;
  final String nativeTitle;

  String get displayTitle => '$titleUk · $nativeTitle';

  static EviLanguage? tryFromCode(Object? value) {
    final normalized = normalizeCode(value);
    for (final language in values) {
      if (language.code == normalized) return language;
    }
    return null;
  }

  static EviLanguage fromCode(Object? value) {
    return tryFromCode(value) ?? EviLanguage.english;
  }

  static String? normalizeCode(Object? value) {
    if (value == null) return null;
    final raw = '$value'.trim().toLowerCase().replaceAll('_', '-');
    if (raw.isEmpty) return null;
    final short = raw.split('-').first;
    switch (short) {
      case 'en':
      case 'eng':
      case 'english':
      case 'англійська':
      case 'англійська мова':
        return 'en';
      case 'de':
      case 'deu':
      case 'ger':
      case 'german':
      case 'deutsch':
      case 'німецька':
      case 'німецька мова':
        return 'de';
      case 'fr':
      case 'fra':
      case 'fre':
      case 'french':
      case 'français':
      case 'французька':
      case 'французька мова':
        return 'fr';
      case 'es':
      case 'spa':
      case 'spanish':
      case 'español':
      case 'іспанська':
      case 'іспанська мова':
        return 'es';
      default:
        return null;
    }
  }
}

class EviStructure {
  const EviStructure._();

  static const int scoredItemCount = 30;
  static const int taskSetCount = 4;
  static const int durationMinutes = 45;

  static const String componentReading = 'reading';
  static const String componentLanguageUse = 'language_use';

  static const String presentationSeparateQuestionsSharedOptions =
      'separate_questions_shared_options';

  static const String presentationGroupedSubquestions =
      'grouped_subquestions';

  static const String readingMatching = 'evi_reading_matching';
  static const String readingSingle = 'evi_reading_single';
  static const String languageUseLexis = 'evi_language_use_lexis';
  static const String languageUseGrammar = 'evi_language_use_grammar';

  static const List<EviTaskQuota> quotas = [
    EviTaskQuota(
      taskKind: readingMatching,
      component: componentReading,
      type: QuestionType.matching,
      scoredItems: 6,
      numberFrom: 1,
      numberTo: 6,
      title: 'Читання: шість окремих текстів зі спільними A–H',
    ),
    EviTaskQuota(
      taskKind: readingSingle,
      component: componentReading,
      type: QuestionType.single,
      scoredItems: 5,
      numberFrom: 7,
      numberTo: 11,
      title: 'Читання: один текст і п’ять запитань',
    ),
    EviTaskQuota(
      taskKind: languageUseLexis,
      component: componentLanguageUse,
      type: QuestionType.gap,
      scoredItems: 10,
      numberFrom: 12,
      numberTo: 21,
      title: 'Використання мови: лексика',
    ),
    EviTaskQuota(
      taskKind: languageUseGrammar,
      component: componentLanguageUse,
      type: QuestionType.gap,
      scoredItems: 9,
      numberFrom: 22,
      numberTo: 30,
      title: 'Використання мови: граматика',
    ),
  ];

  static int get quotaScoredItemCount =>
      quotas.fold<int>(0, (total, quota) => total + quota.scoredItems);

  static bool get hasValidOfficialTotals =>
      quotas.length == taskSetCount && quotaScoredItemCount == scoredItemCount;

  static String inferComponent(String taskKind) {
    switch (normalizeTaskKind(taskKind)) {
      case readingMatching:
      case readingSingle:
        return componentReading;
      case languageUseLexis:
      case languageUseGrammar:
        return componentLanguageUse;
      default:
        return '';
    }
  }

  static String presentationModeForTaskKind(Object? value) {
    switch (normalizeTaskKind(value)) {
      case readingMatching:
        return presentationSeparateQuestionsSharedOptions;
      case readingSingle:
      case languageUseLexis:
      case languageUseGrammar:
        return presentationGroupedSubquestions;
      default:
        return presentationGroupedSubquestions;
    }
  }

  static bool isGroupedPresentation(Object? value) =>
      '$value'.trim() == presentationGroupedSubquestions;

  static bool isSeparateSharedOptionsPresentation(Object? value) =>
      '$value'.trim() == presentationSeparateQuestionsSharedOptions;

  static String normalizeTaskKind(Object? value) {
    final raw = '$value'.trim();
    switch (raw) {
      case 'task1_matching':
        return readingMatching;
      case 'task2_reading':
        return readingSingle;
      case 'task3_use_of_english':
        return languageUseLexis;
      case 'task4_use_of_english':
        return languageUseGrammar;
      default:
        return raw;
    }
  }

  static String defaultInstruction(String taskKind) {
    switch (normalizeTaskKind(taskKind)) {
      case readingMatching:
        return 'Завдання 1–6: прочитайте окремий текст і доберіть до нього '
            'один варіант зі спільного списку A–H. Кожну букву можна '
            'використати лише один раз; два варіанти зайві.';
      case readingSingle:
        return 'Прочитайте один великий текст і для завдань 7–11 '
            'виберіть по одній правильній відповіді.';
      case languageUseLexis:
        return 'Заповніть пропуски 12–21, вибираючи лексично правильний варіант.';
      case languageUseGrammar:
        return 'Заповніть пропуски 22–30, вибираючи граматично правильний варіант.';
      default:
        return '';
    }
  }
}

class EviTaskQuota {
  const EviTaskQuota({
    required this.taskKind,
    required this.component,
    required this.type,
    required this.scoredItems,
    required this.numberFrom,
    required this.numberTo,
    required this.title,
  });

  final String taskKind;
  final String component;
  final QuestionType type;
  final int scoredItems;
  final int numberFrom;
  final int numberTo;
  final String title;
}

class EviLanguageAvailability {
  const EviLanguageAvailability({
    required this.language,
    required this.questionCount,
    required this.groupCount,
    required this.isComplete,
  });

  final EviLanguage language;
  final int questionCount;
  final int groupCount;
  final bool isComplete;
}
