import 'package:mentorix/utils/efvv_structure.dart';

class EfvvSubjectAvailability {
  const EfvvSubjectAvailability({
    required this.id,
    required this.code,
    required this.title,
    required this.shortTitle,
    required this.programYear,
    required this.questionCount,
    required this.durationSeconds,
    required this.optionCount,
    required this.blueprintVersion,
    required this.selectionStrategy,
    required this.sourceTitle,
    required this.sourceUrl,
    required this.availableQuestions,
    required this.completeSetCount,
    required this.availableBySectionCode,
    required this.hasAllTopics,
  });

  final int id;
  final String code;
  final String title;
  final String shortTitle;
  final int programYear;
  final int questionCount;
  final int durationSeconds;
  final int optionCount;
  final String blueprintVersion;
  final String selectionStrategy;
  final String sourceTitle;
  final String sourceUrl;
  final int availableQuestions;
  final int completeSetCount;
  final Map<String, int> availableBySectionCode;
  final bool hasAllTopics;

  bool get canBuildOfficial => completeSetCount > 0;
  int get durationMinutes => durationSeconds ~/ 60;
  EfvvSubjectBlueprint? get blueprint => EfvvStructure.byCode(code);
}

class EfvvSectionResult {
  const EfvvSectionResult({
    required this.code,
    required this.title,
    required this.correct,
    required this.total,
  });

  final String code;
  final String title;
  final int correct;
  final int total;

  double get percent => total == 0 ? 0 : correct * 100 / total;
}

class EfvvTopicResult {
  const EfvvTopicResult({
    required this.code,
    required this.title,
    required this.correct,
    required this.total,
  });

  final String code;
  final String title;
  final int correct;
  final int total;

  double get percent => total == 0 ? 0 : correct * 100 / total;
}
