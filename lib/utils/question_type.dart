enum QuestionType {
  single('single', 'Одна правильна відповідь'),
  gap('gap', 'Заповнення пропуску'),
  matching('matching', 'Встановлення відповідності');

  const QuestionType(this.id, this.title);

  final String id;
  final String title;

  static QuestionType fromId(String id) {
    return QuestionType.values.firstWhere(
      (type) => type.id == id,
      orElse: () => QuestionType.single,
    );
  }
}
