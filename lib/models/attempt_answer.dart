class AttemptAnswer {
  const AttemptAnswer({
    required this.questionId,
    required this.answerId,
    required this.isCorrect,
  });

  final int questionId;
  final int answerId;
  final bool isCorrect;

  factory AttemptAnswer.fromMap(Map<String, Object?> map) {
    return AttemptAnswer(
      questionId: map['question_id'] as int,
      answerId: map['answer_id'] as int,
      isCorrect: (map['is_correct'] as int) == 1,
    );
  }
}
