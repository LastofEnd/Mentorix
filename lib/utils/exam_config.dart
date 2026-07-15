import 'package:mentorix/utils/evi_structure.dart';
import 'package:mentorix/utils/question_type.dart';

enum ExamType {
  evi('evi', 'ЄВІ', 'Іноземна мова', EviStructure.durationMinutes),
  tznk('tznk', 'ТЗНК', 'Тест загальної навчальної компетентності', 75),
  efvv('efvv', 'ЄФВВ', 'Єдине фахове вступне випробування', 180);

  const ExamType(this.id, this.shortTitle, this.fullTitle, this.durationMinutes);

  final String id;
  final String shortTitle;
  final String fullTitle;
  final int durationMinutes;

  static ExamType fromId(String id) {
    return ExamType.values.firstWhere(
      (exam) => exam.id == id,
      orElse: () => ExamType.evi,
    );
  }
}

class ExamRule {
  const ExamRule({
    required this.examType,
    this.singleCount = 0,
    this.gapCount = 0,
    this.matchingCount = 0,
    this.microtextGroupCount = 0,
  });

  final ExamType examType;
  final int singleCount;
  final int gapCount;
  final int matchingCount;
  final int microtextGroupCount;

  int get requiredUnits =>
      singleCount + gapCount + matchingCount + microtextGroupCount;
}

class ExamRules {
  const ExamRules._();

  static const Map<ExamType, ExamRule> rules = {
    ExamType.evi: ExamRule(
      examType: ExamType.evi,
      matchingCount: 6,
      singleCount: 5,
      gapCount: 19,
    ),
    ExamType.tznk: ExamRule(
      examType: ExamType.tznk,
      microtextGroupCount: 4,
      singleCount: 23,
    ),
    ExamType.efvv: ExamRule(
      examType: ExamType.efvv,
      singleCount: 140,
    ),
  };

  static ExamRule of(ExamType type) => rules[type]!;
}

class ExamQuestionRequirement {
  const ExamQuestionRequirement(this.type, this.count);

  final QuestionType type;
  final int count;
}
