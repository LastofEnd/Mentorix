import 'package:mentorix/utils/evi_structure.dart';
import 'package:mentorix/utils/exam_config.dart';
import 'package:mentorix/utils/question_type.dart';
import 'package:mentorix/models/answer_option.dart';
import 'package:mentorix/models/question_visual.dart';

class Question {
  const Question({
    required this.id,
    required this.examType,
    required this.type,
    required this.text,
    required this.explanation,
    required this.answers,
    this.languageCode,
    this.groupId,
    this.groupTitle,
    this.groupPassage,
    this.groupTaskKind,
    this.groupComponent,
    this.groupPresentationMode,
    this.groupInstructions,
    this.positionInGroup = 0,
    this.groupVisuals = const [],
    this.visuals = const [],
    this.efvvSubjectId,
    this.efvvSubjectCode,
    this.efvvSubjectTitle,
    this.efvvSectionId,
    this.efvvSectionCode,
    this.efvvSectionTitle,
    this.efvvTopicId,
    this.efvvTopicCode,
    this.efvvTopicTitle,
    this.cognitiveLevel,
    this.difficulty,
    this.programVersion,
    this.sourceReference,
    this.stableKey,
    this.isActive = true,
  });

  final int id;
  final ExamType examType;
  final QuestionType type;
  final String text;
  final String explanation;
  final List<AnswerOption> answers;
  final String? languageCode;
  final int? groupId;
  final String? groupTitle;
  final String? groupPassage;
  final String? groupTaskKind;
  final String? groupComponent;
  final String? groupPresentationMode;
  final String? groupInstructions;
  final int positionInGroup;
  final List<QuestionVisual> groupVisuals;
  final List<QuestionVisual> visuals;
  final int? efvvSubjectId;
  final String? efvvSubjectCode;
  final String? efvvSubjectTitle;
  final int? efvvSectionId;
  final String? efvvSectionCode;
  final String? efvvSectionTitle;
  final int? efvvTopicId;
  final String? efvvTopicCode;
  final String? efvvTopicTitle;
  final String? cognitiveLevel;
  final String? difficulty;
  final String? programVersion;
  final String? sourceReference;
  final String? stableKey;
  final bool isActive;

  bool get hasGroup => groupId != null;
  EviLanguage? get eviLanguage => EviLanguage.tryFromCode(languageCode);

  AnswerOption? get correctAnswer {
    for (final answer in answers) {
      if (answer.isCorrect) return answer;
    }
    return null;
  }

  factory Question.fromMap(
    Map<String, Object?> map,
    List<AnswerOption> answers, {
    List<QuestionVisual>? visuals,
    List<QuestionVisual>? groupVisuals,
  }) {
    return Question(
      id: map['id'] as int,
      examType: ExamType.fromId(map['exam_type'] as String),
      type: QuestionType.fromId(map['type'] as String),
      languageCode: EviLanguage.normalizeCode(
        map['language_code'] ?? map['group_language_code'],
      ),
      text: map['text'] as String,
      explanation: (map['explanation'] as String?) ?? '',
      groupId: map['group_id'] as int?,
      groupTitle: map['group_title'] as String?,
      groupPassage: map['group_passage'] as String?,
      groupTaskKind: map['group_task_kind'] as String?,
      groupComponent: map['group_component'] as String?,
      groupPresentationMode: map['group_presentation_mode'] as String?,
      groupInstructions: map['group_instructions'] as String?,
      positionInGroup: (map['position_in_group'] as int?) ?? 0,
      groupVisuals: groupVisuals ?? const [],
      visuals: visuals ?? QuestionVisual.listFromJson(map['visuals_json'] as String?),
      efvvSubjectId: map['efvv_subject_id'] as int?,
      efvvSubjectCode: map['efvv_subject_code'] as String?,
      efvvSubjectTitle: map['efvv_subject_title'] as String?,
      efvvSectionId: map['efvv_section_id'] as int?,
      efvvSectionCode: map['efvv_section_code'] as String?,
      efvvSectionTitle: map['efvv_section_title'] as String?,
      efvvTopicId: map['efvv_topic_id'] as int?,
      efvvTopicCode: map['efvv_topic_code'] as String?,
      efvvTopicTitle: map['efvv_topic_title'] as String?,
      cognitiveLevel: map['cognitive_level'] as String?,
      difficulty: map['difficulty'] as String?,
      programVersion: map['program_version'] as String?,
      sourceReference: map['source_reference'] as String?,
      stableKey: map['stable_key'] as String?,
      isActive: (map['is_active'] as int?) != 0,
      answers: answers,
    );
  }
}
