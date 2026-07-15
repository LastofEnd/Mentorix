import 'package:mentorix/utils/evi_structure.dart';
import 'package:mentorix/utils/exam_config.dart';

enum AttemptMode {
  official('official'),
  training('training'),
  mistakeReview('mistake_review');

  const AttemptMode(this.id);

  final String id;

  static AttemptMode fromId(Object? value) {
    final id = '$value';
    return AttemptMode.values.firstWhere(
      (mode) => mode.id == id,
      orElse: () => AttemptMode.official,
    );
  }
}

class Attempt {
  const Attempt({
    required this.id,
    required this.examType,
    required this.startedAt,
    this.finishedAt,
    required this.durationSeconds,
    required this.totalQuestions,
    required this.correctCount,
    required this.score,
    required this.maxScore,
    required this.isFinished,
    this.languageCode,
    this.mode = AttemptMode.official,
    this.efvvSubjectId,
    this.efvvSubjectCode,
    this.efvvSubjectTitle,
    this.blueprintVersion,
  });

  final int id;
  final ExamType examType;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final int durationSeconds;
  final int totalQuestions;
  final int correctCount;
  final int score;
  final int maxScore;
  final bool isFinished;
  final String? languageCode;
  final AttemptMode mode;
  final int? efvvSubjectId;
  final String? efvvSubjectCode;
  final String? efvvSubjectTitle;
  final String? blueprintVersion;

  bool get isMistakeReview => mode == AttemptMode.mistakeReview;

  factory Attempt.fromMap(Map<String, Object?> map) {
    return Attempt(
      id: map['id'] as int,
      examType: ExamType.fromId(map['exam_type'] as String),
      startedAt: DateTime.parse(map['started_at'] as String),
      finishedAt: map['finished_at'] == null
          ? null
          : DateTime.parse(map['finished_at'] as String),
      durationSeconds: map['duration_seconds'] as int,
      totalQuestions: map['total_questions'] as int,
      correctCount: map['correct_count'] as int,
      score: map['score'] as int,
      maxScore: map['max_score'] as int,
      isFinished: (map['is_finished'] as int) == 1,
      languageCode: EviLanguage.normalizeCode(map['language_code']),
      mode: AttemptMode.fromId(map['attempt_mode']),
      efvvSubjectId: map['efvv_subject_id'] as int?,
      efvvSubjectCode: map['efvv_subject_code'] as String?,
      efvvSubjectTitle: map['efvv_subject_title'] as String?,
      blueprintVersion: map['blueprint_version'] as String?,
    );
  }
}
