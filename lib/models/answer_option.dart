import 'package:mentorix/models/question_visual.dart';

class AnswerOption {
  const AnswerOption({
    required this.id,
    required this.questionId,
    required this.label,
    required this.text,
    required this.isCorrect,
    this.visuals = const [],
  });

  final int id;
  final int questionId;
  final String label;
  final String text;
  final bool isCorrect;
  final List<QuestionVisual> visuals;

  factory AnswerOption.fromMap(Map<String, Object?> map) {
    return AnswerOption(
      id: map['id'] as int,
      questionId: map['question_id'] as int,
      label: map['label'] as String,
      text: map['text'] as String,
      isCorrect: (map['is_correct'] as int) == 1,
    );
  }

  AnswerOption copyWith({List<QuestionVisual>? visuals}) {
    return AnswerOption(
      id: id,
      questionId: questionId,
      label: label,
      text: text,
      isCorrect: isCorrect,
      visuals: visuals ?? this.visuals,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'question_id': questionId,
      'label': label,
      'text': text,
      'is_correct': isCorrect ? 1 : 0,
    };
  }
}
