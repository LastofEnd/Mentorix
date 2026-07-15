import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import 'package:mentorix/utils/sha256.dart';

import 'package:mentorix/utils/evi_structure.dart';
import 'package:mentorix/utils/efvv_structure.dart';
import 'package:mentorix/utils/exam_config.dart';
import 'package:mentorix/utils/question_type.dart';
import 'package:mentorix/utils/tznk_structure.dart';
import 'package:mentorix/data/app_database.dart';
import 'package:mentorix/models/answer_option.dart';
import 'package:mentorix/models/efvv_subject.dart';
import 'package:mentorix/models/question.dart';
import 'package:mentorix/models/question_visual.dart';

class QuestionRepository {
  QuestionRepository({AppDatabase? db}) : _db = db ?? AppDatabase.instance;

  final AppDatabase _db;

  static const String _groupColumns = '''
    g.language_code AS group_language_code,
    g.title AS group_title,
    g.passage AS group_passage,
    g.task_kind AS group_task_kind,
    g.component AS group_component,
    g.presentation_mode AS group_presentation_mode,
    g.instructions AS group_instructions,
    (SELECT s.code FROM efvv_subjects s WHERE s.id = q.efvv_subject_id) AS efvv_subject_code,
    (SELECT s.title FROM efvv_subjects s WHERE s.id = q.efvv_subject_id) AS efvv_subject_title,
    (SELECT sec.code FROM efvv_sections sec WHERE sec.id = q.efvv_section_id) AS efvv_section_code,
    (SELECT sec.title FROM efvv_sections sec WHERE sec.id = q.efvv_section_id) AS efvv_section_title,
    (SELECT t.code FROM efvv_topics t WHERE t.id = q.efvv_topic_id) AS efvv_topic_code,
    (SELECT t.title FROM efvv_topics t WHERE t.id = q.efvv_topic_id) AS efvv_topic_title
  ''';

  Future<List<Question>> getQuestionsForAttempt(int attemptId) async {
    final db = await _db.database;
    final rows = await db.rawQuery('''
      SELECT q.*, $_groupColumns, aq.position_index
      FROM attempt_questions aq
      INNER JOIN questions q ON q.id = aq.question_id
      LEFT JOIN question_groups g ON g.id = q.group_id
      WHERE aq.attempt_id = ?
      ORDER BY aq.position_index ASC
    ''', [attemptId]);
    return _hydrateQuestions(rows, attemptId: attemptId);
  }

  Future<List<EviLanguageAvailability>> getAvailableEviLanguages() async {
    final db = await _db.database;
    final rows = await db.rawQuery('''
      SELECT
        l.code,
        l.title_uk,
        l.native_title,
        l.sort_order,
        g.id AS group_id,
        g.task_kind,
        g.type,
        g.presentation_mode,
        COUNT(q.id) AS question_count
      FROM exam_languages l
      INNER JOIN question_groups g
        ON g.language_code = l.code
       AND g.exam_type = 'evi'
      INNER JOIN questions q
        ON q.group_id = g.id
       AND q.exam_type = 'evi'
       AND q.language_code = l.code
      GROUP BY l.code, g.id
      ORDER BY l.sort_order ASC, g.id ASC
    ''');

    final byLanguage = <String, List<Map<String, Object?>>>{};
    for (final row in rows) {
      final code = EviLanguage.normalizeCode(row['code']);
      if (code == null) continue;
      byLanguage.putIfAbsent(code, () => []).add(row);
    }

    final result = <EviLanguageAvailability>[];
    for (final language in EviLanguage.values) {
      final groups = byLanguage[language.code] ?? const <Map<String, Object?>>[];
      if (groups.isEmpty) continue;
      final questionCount = groups.fold<int>(
        0,
        (total, row) => total + ((row['question_count'] as num?)?.toInt() ?? 0),
      );
      var complete = EviStructure.hasValidOfficialTotals;
      for (final quota in EviStructure.quotas) {
        final matchingGroups = groups.where(
          (row) =>
              EviStructure.normalizeTaskKind(row['task_kind']) == quota.taskKind &&
              '${row['type']}' == quota.type.id &&
              '${row['presentation_mode']}' ==
                  EviStructure.presentationModeForTaskKind(quota.taskKind) &&
              ((row['question_count'] as num?)?.toInt() ?? 0) == quota.scoredItems,
        );
        if (matchingGroups.isEmpty) {
          complete = false;
          break;
        }
      }
      result.add(EviLanguageAvailability(
        language: language,
        questionCount: questionCount,
        groupCount: groups.length,
        isComplete: complete,
      ));
    }
    return result;
  }

  Future<List<EfvvSubjectAvailability>> getAvailableEfvvSubjects() async {
    final db = await _db.database;
    final subjectRows = await db.rawQuery('''
      SELECT
        s.*,
        COUNT(v.id) AS available_questions
      FROM efvv_subjects s
      LEFT JOIN (
        SELECT q.id, q.efvv_subject_id
        FROM questions q
        WHERE q.exam_type = 'efvv'
          AND q.is_active = 1
          AND q.efvv_subject_id IS NOT NULL
          AND q.efvv_section_id IS NOT NULL
          AND q.efvv_topic_id IS NOT NULL
          AND (SELECT COUNT(*) FROM answer_options ao WHERE ao.question_id = q.id) = 4
          AND (SELECT COUNT(*) FROM answer_options ao WHERE ao.question_id = q.id AND ao.is_correct = 1) = 1
      ) v ON v.efvv_subject_id = s.id
      WHERE s.is_enabled = 1
      GROUP BY s.id
      HAVING COUNT(v.id) > 0
      ORDER BY s.id ASC
    ''');
    final result = <EfvvSubjectAvailability>[];
    for (final row in subjectRows) {
      final subjectId = row['id'] as int;
      final sectionRows = await db.rawQuery('''
        SELECT sec.code, COUNT(q.id) AS available_count
        FROM efvv_sections sec
        LEFT JOIN questions q
          ON q.efvv_section_id = sec.id
         AND q.exam_type = 'efvv'
         AND q.is_active = 1
         AND (SELECT COUNT(*) FROM answer_options ao WHERE ao.question_id = q.id) = 4
         AND (SELECT COUNT(*) FROM answer_options ao WHERE ao.question_id = q.id AND ao.is_correct = 1) = 1
        WHERE sec.subject_id = ?
        GROUP BY sec.id
      ''', [subjectId]);
      final topicRows = await db.rawQuery('''
        SELECT t.id, COUNT(q.id) AS available_count
        FROM efvv_topics t
        INNER JOIN efvv_sections sec ON sec.id = t.section_id
        LEFT JOIN questions q
          ON q.efvv_topic_id = t.id
         AND q.exam_type = 'efvv'
         AND q.is_active = 1
         AND (SELECT COUNT(*) FROM answer_options ao WHERE ao.question_id = q.id) = 4
         AND (SELECT COUNT(*) FROM answer_options ao WHERE ao.question_id = q.id AND ao.is_correct = 1) = 1
        WHERE sec.subject_id = ?
        GROUP BY t.id
      ''', [subjectId]);
      final availableBySection = <String, int>{
        for (final section in sectionRows)
          '${section['code']}': (section['available_count'] as num?)?.toInt() ?? 0,
      };
      final hasAllTopics = topicRows.isNotEmpty && topicRows.every(
        (topic) => ((topic['available_count'] as num?)?.toInt() ?? 0) > 0,
      );
      final blueprint = EfvvStructure.byCode('${row['code']}');
      final availableQuestions = (row['available_questions'] as num?)?.toInt() ?? 0;
      final completeSets = blueprint == null
          ? 0
          : EfvvStructure.maxCompleteSets(
              subject: blueprint,
              availableBySection: availableBySection,
              totalAvailable: availableQuestions,
              hasAllTopics: hasAllTopics,
            );
      result.add(EfvvSubjectAvailability(
        id: subjectId,
        code: '${row['code']}',
        title: '${row['title']}',
        shortTitle: '${row['short_title']}',
        programYear: (row['program_year'] as num).toInt(),
        questionCount: (row['question_count'] as num).toInt(),
        durationSeconds: (row['duration_seconds'] as num).toInt(),
        optionCount: (row['option_count'] as num).toInt(),
        blueprintVersion: '${row['blueprint_version']}',
        selectionStrategy: '${row['selection_strategy']}',
        sourceTitle: '${row['source_title']}',
        sourceUrl: '${row['source_url']}',
        availableQuestions: availableQuestions,
        completeSetCount: completeSets,
        availableBySectionCode: availableBySection,
        hasAllTopics: hasAllTopics,
      ));
    }
    return result;
  }

  Future<EfvvSubjectAvailability?> getEfvvSubject(int subjectId) async {
    final subjects = await getAvailableEfvvSubjects();
    for (final subject in subjects) {
      if (subject.id == subjectId) return subject;
    }
    return null;
  }

  Future<List<Question>> getValidEfvvQuestions({
    required int subjectId,
    int? sectionId,
    int? topicId,
    int? count,
  }) async {
    final db = await _db.database;
    final where = <String>[
      "q.exam_type = 'efvv'",
      'q.efvv_subject_id = ?',
      'q.is_active = 1',
      '(SELECT COUNT(*) FROM answer_options ao WHERE ao.question_id = q.id) = 4',
      '(SELECT COUNT(*) FROM answer_options ao WHERE ao.question_id = q.id AND ao.is_correct = 1) = 1',
    ];
    final args = <Object?>[subjectId];
    if (sectionId != null) {
      where.add('q.efvv_section_id = ?');
      args.add(sectionId);
    }
    if (topicId != null) {
      where.add('q.efvv_topic_id = ?');
      args.add(topicId);
    }
    final rows = List<Map<String, Object?>>.from(await db.rawQuery('''
      SELECT q.*, $_groupColumns
      FROM questions q
      LEFT JOIN question_groups g ON g.id = q.group_id
      WHERE ${where.join(' AND ')}
    ''', args));
    rows.shuffle(Random());
    return _hydrateQuestions(count == null ? rows : rows.take(count).toList());
  }

  Future<Map<String, int>> getEfvvSectionIdsByCode(int subjectId) async {
    final db = await _db.database;
    final rows = await db.query(
      'efvv_sections',
      columns: ['id', 'code'],
      where: 'subject_id = ?',
      whereArgs: [subjectId],
    );
    return {for (final row in rows) '${row['code']}': row['id'] as int};
  }

  Future<List<int>> getEfvvTopicIds(int subjectId) async {
    final db = await _db.database;
    final rows = await db.rawQuery('''
      SELECT t.id
      FROM efvv_topics t
      INNER JOIN efvv_sections sec ON sec.id = t.section_id
      WHERE sec.subject_id = ?
      ORDER BY sec.sort_order ASC, t.sort_order ASC
    ''', [subjectId]);
    return rows.map((row) => row['id'] as int).toList();
  }

  Future<List<Question>> getRandomQuestions({
    required ExamType examType,
    required QuestionType type,
    required int count,
    List<int>? sourceQuestionIds,
    String? languageCode,
  }) async {
    final db = await _db.database;
    final where = <String>['q.exam_type = ?', 'q.type = ?'];
    final args = <Object?>[examType.id, type.id];
    final normalizedLanguage = EviLanguage.normalizeCode(languageCode);
    if (examType == ExamType.evi && normalizedLanguage != null) {
      where.add('q.language_code = ?');
      args.add(normalizedLanguage);
    }

    if (sourceQuestionIds != null) {
      if (sourceQuestionIds.isEmpty) return [];
      where.add('q.id IN (${List.filled(sourceQuestionIds.length, '?').join(',')})');
      args.addAll(sourceQuestionIds);
    }

    final rows = List<Map<String, Object?>>.from(await db.rawQuery('''
      SELECT q.*, $_groupColumns
      FROM questions q
      LEFT JOIN question_groups g ON g.id = q.group_id
      WHERE ${where.join(' AND ')}
    ''', args));
    rows.shuffle(Random());
    return _hydrateQuestions(rows.take(count).toList());
  }

  Future<List<Question>> getRandomQuestionsByTaskKind({
    required ExamType examType,
    required QuestionType type,
    required String taskKind,
    required int count,
    String? languageCode,
  }) async {
    final db = await _db.database;
    final normalizedLanguage = EviLanguage.normalizeCode(languageCode);
    final where = <String>[
      'q.exam_type = ?',
      'q.type = ?',
      'g.task_kind = ?',
    ];
    final args = <Object?>[examType.id, type.id, taskKind.trim()];
    if (examType == ExamType.evi && normalizedLanguage != null) {
      where.add('q.language_code = ?');
      args.add(normalizedLanguage);
    }
    final rows = List<Map<String, Object?>>.from(await db.rawQuery('''
      SELECT q.*, $_groupColumns
      FROM questions q
      INNER JOIN question_groups g ON g.id = q.group_id
      WHERE ${where.join(' AND ')}
      ORDER BY q.position_in_group ASC, q.id ASC
    ''', args));
    rows.shuffle(Random());
    return _hydrateQuestions(rows.take(count).toList());
  }

  Future<List<int>> getRandomGroupIds({
    required ExamType examType,
    required QuestionType type,
    required int count,
    String? taskKind,
    int? minQuestions,
    String? languageCode,
    bool exactQuestionCount = false,
  }) async {
    final db = await _db.database;
    final where = <String>['g.exam_type = ?', 'g.type = ?'];
    final args = <Object?>[examType.id, type.id];
    final normalizedLanguage = EviLanguage.normalizeCode(languageCode);
    if (examType == ExamType.evi && normalizedLanguage != null) {
      where.add('g.language_code = ?');
      args.add(normalizedLanguage);
    }

    if (taskKind != null && taskKind.trim().isNotEmpty) {
      where.add('g.task_kind = ?');
      args.add(taskKind.trim());
    }

    final having = minQuestions == null
        ? ''
        : exactQuestionCount
            ? 'HAVING COUNT(q.id) = ?'
            : 'HAVING COUNT(q.id) >= ?';
    if (minQuestions != null) args.add(minQuestions);

    final rows = List<Map<String, Object?>>.from(await db.rawQuery('''
      SELECT g.id, COUNT(q.id) AS question_count
      FROM question_groups g
      INNER JOIN questions q ON q.group_id = g.id
      WHERE ${where.join(' AND ')}
      GROUP BY g.id
      $having
    ''', args));
    rows.shuffle(Random());
    return rows.take(count).map((row) => row['id'] as int).toList();
  }

  Future<List<int>> getRandomGroupIdsWithAtLeastQuestions({
    required ExamType examType,
    required QuestionType type,
    required int minQuestions,
    required int count,
    String? taskKind,
    String? languageCode,
    bool exactQuestionCount = false,
  }) {
    return getRandomGroupIds(
      examType: examType,
      type: type,
      count: count,
      taskKind: taskKind,
      minQuestions: minQuestions,
      languageCode: languageCode,
      exactQuestionCount: exactQuestionCount,
    );
  }

  Future<List<int>> getRandomGroupIdsByTextKeywords({
    required ExamType examType,
    required QuestionType type,
    required List<String> keywords,
    required int minQuestions,
    required int count,
  }) async {
    if (keywords.isEmpty) return [];
    final db = await _db.database;
    final likeParts = <String>[];
    final args = <Object?>[examType.id, type.id];
    for (final keyword in keywords) {
      final value = keyword.trim();
      if (value.isEmpty) continue;
      likeParts.add('(g.title LIKE ? OR g.passage LIKE ?)');
      args.add('%$value%');
      args.add('%$value%');
    }
    if (likeParts.isEmpty) return [];
    args.add(minQuestions);

    final rows = List<Map<String, Object?>>.from(await db.rawQuery('''
      SELECT g.id, COUNT(q.id) AS question_count
      FROM question_groups g
      INNER JOIN questions q ON q.group_id = g.id
      WHERE g.exam_type = ? AND g.type = ? AND (${likeParts.join(' OR ')})
      GROUP BY g.id
      HAVING COUNT(q.id) >= ?
    ''', args));
    rows.shuffle(Random());
    return rows.take(count).map((row) => row['id'] as int).toList();
  }

  Future<List<Question>> getQuestionsByGroupIds(List<int> groupIds) async {
    if (groupIds.isEmpty) return [];
    final db = await _db.database;
    final placeholders = List.filled(groupIds.length, '?').join(',');
    final rows = await db.rawQuery('''
      SELECT q.*, $_groupColumns
      FROM questions q
      LEFT JOIN question_groups g ON g.id = q.group_id
      WHERE q.group_id IN ($placeholders)
      ORDER BY q.group_id ASC, q.position_in_group ASC, q.id ASC
    ''', groupIds);
    return _hydrateQuestions(rows);
  }

  Future<List<Question>> getQuestionsByGroupId(int groupId) =>
      getQuestionsByGroupIds([groupId]);
      
  Future<List<int>> getUnresolvedMistakeQuestionIds(
    ExamType examType, {
    int recentAttemptLimit = 10,
    int maxQuestions = 100,
    String? languageCode,
    int? efvvSubjectId,
  }) async {
    final db = await _db.database;
    final safeAttemptLimit = recentAttemptLimit.clamp(1, 100).toInt();
    final safeQuestionLimit = maxQuestions.clamp(1, 100).toInt();
    final normalizedLanguage = EviLanguage.normalizeCode(languageCode);
    final languageWhere = examType == ExamType.evi && normalizedLanguage != null
        ? 'AND language_code = ?'
        : '';
    final subjectWhere = examType == ExamType.efvv && efvvSubjectId != null
        ? 'AND efvv_subject_id = ?'
        : '';
    final args = <Object?>[examType.id];
    if (languageWhere.isNotEmpty) args.add(normalizedLanguage);
    if (subjectWhere.isNotEmpty) args.add(efvvSubjectId);
    args.add(safeAttemptLimit);
    args.add(safeQuestionLimit);
    final rows = await db.rawQuery('''
      WITH recent_attempts AS (
        SELECT
          id,
          COALESCE(finished_at, started_at) AS completed_at
        FROM attempts
        WHERE exam_type = ?
          AND is_finished = 1
          $languageWhere
          $subjectWhere
        ORDER BY datetime(COALESCE(finished_at, started_at)) DESC, id DESC
        LIMIT ?
      ),
      question_history AS (
        SELECT
          aq.question_id AS question_id,
          MAX(CASE WHEN aa.is_correct = 1 THEN 1 ELSE 0 END) AS has_correct,
          MAX(
            CASE
              WHEN aa.id IS NULL OR aa.is_correct = 0 THEN 1
              ELSE 0
            END
          ) AS has_error,
          MAX(ra.completed_at) AS last_seen_at
        FROM recent_attempts ra
        INNER JOIN attempt_questions aq ON aq.attempt_id = ra.id
        LEFT JOIN attempt_answers aa
          ON aa.attempt_id = aq.attempt_id
         AND aa.question_id = aq.question_id
        GROUP BY aq.question_id
      )
      SELECT question_id
      FROM question_history
      WHERE has_error = 1
        AND has_correct = 0
      ORDER BY datetime(last_seen_at) DESC, question_id DESC
      LIMIT ?
    ''', args);
    return rows.map((row) => row['question_id'] as int).toList();
  }

  Future<List<Question>> getQuestionsByIds(List<int> ids) async {
    if (ids.isEmpty) return [];
    final db = await _db.database;
    final placeholders = List.filled(ids.length, '?').join(',');
    final rows = await db.rawQuery('''
      SELECT q.*, $_groupColumns
      FROM questions q
      LEFT JOIN question_groups g ON g.id = q.group_id
      WHERE q.id IN ($placeholders)
    ''', ids);
    final questions = await _hydrateQuestions(rows);
    final byId = {for (final question in questions) question.id: question};
    return ids.where(byId.containsKey).map((id) => byId[id]!).toList();
  }

  Future<int> insertGroup({
    required ExamType examType,
    required QuestionType type,
    required String title,
    required String passage,
    String? languageCode,
    String taskKind = '',
    String component = '',
    String presentationMode = '',
    String instructions = '',
    String sourceNote = '',
    List<Map<String, Object?>> visuals = const [],
  }) async {
    final db = await _db.database;
    final normalizedLanguage = examType == ExamType.evi
        ? EviLanguage.normalizeCode(languageCode)
        : null;
    if (examType == ExamType.evi && normalizedLanguage == null) {
      throw const FormatException('Група ЄВІ повинна містити languageCode.');
    }
    final normalizedTaskKind = examType == ExamType.evi
        ? EviStructure.normalizeTaskKind(taskKind)
        : taskKind.trim();
    final resolvedComponent = component.trim().isNotEmpty
        ? component.trim()
        : examType == ExamType.tznk
            ? TznkStructure.inferComponent(normalizedTaskKind)
            : examType == ExamType.evi
                ? EviStructure.inferComponent(normalizedTaskKind)
                : '';
    final resolvedPresentation = presentationMode.trim().isNotEmpty
        ? presentationMode.trim()
        : examType == ExamType.tznk
            ? TznkStructure.inferPresentationMode(normalizedTaskKind)
            : examType == ExamType.evi
                ? EviStructure.presentationModeForTaskKind(normalizedTaskKind)
                : TznkStructure.presentationSingleQuestion;
    final resolvedInstructions = instructions.trim().isNotEmpty
        ? instructions.trim()
        : examType == ExamType.tznk
            ? TznkStructure.defaultInstruction(normalizedTaskKind)
            : examType == ExamType.evi
                ? EviStructure.defaultInstruction(normalizedTaskKind)
                : '';

    return db.transaction((txn) async {
      final groupId = await txn.insert('question_groups', {
        'exam_type': examType.id,
        'language_code': normalizedLanguage,
        'type': type.id,
        'task_kind': normalizedTaskKind,
        'component': resolvedComponent,
        'presentation_mode': resolvedPresentation,
        'instructions': resolvedInstructions,
        'source_note': sourceNote.trim(),
        'title': title,
        'passage': passage,
        'created_at': DateTime.now().toIso8601String(),
      });
      if (visuals.isNotEmpty) {
        await _replaceOwnerVisuals(
          txn,
          ownerId: groupId,
          ownerTable: 'group_content_blocks',
          ownerColumn: 'group_id',
          visuals: visuals,
        );
      }
      return groupId;
    });
  }

  Future<bool> insertQuestion({
    required ExamType examType,
    required QuestionType type,
    String? languageCode,
    int? groupId,
    int? positionInGroup,
    required String text,
    required String explanation,
    required List<ImportedAnswer> answers,
    List<Map<String, Object?>> visuals = const [],
  }) async {
    var normalizedLanguage = examType == ExamType.evi
        ? EviLanguage.normalizeCode(languageCode)
        : null;
    final correctCount = answers.where((answer) => answer.isCorrect).length;
    if (correctCount != 1) {
      throw Exception('Питання повинно мати рівно одну правильну відповідь.');
    }

    final db = await _db.database;
    if (examType == ExamType.evi && normalizedLanguage == null && groupId != null) {
      final groupRows = await db.query(
        'question_groups',
        columns: ['language_code'],
        where: 'id = ?',
        whereArgs: [groupId],
        limit: 1,
      );
      if (groupRows.isNotEmpty) {
        normalizedLanguage = EviLanguage.normalizeCode(
          groupRows.first['language_code'],
        );
      }
    }
    if (examType == ExamType.evi && normalizedLanguage == null) {
      throw const FormatException('Питання ЄВІ повинно містити languageCode.');
    }
    final hash = _makeQuestionHash(
      examType: examType,
      type: type,
      text: text,
      answers: answers,
      languageCode: normalizedLanguage,
    );

    return db.transaction((txn) async {
      var resolvedPosition = positionInGroup ?? 0;
      if (groupId != null && positionInGroup == null) {
        final result = await txn.rawQuery(
          'SELECT COUNT(*) AS count FROM questions WHERE group_id = ?',
          [groupId],
        );
        resolvedPosition = Sqflite.firstIntValue(result) ?? 0;
      }

      final questionId = await txn.insert(
        'questions',
        {
          'exam_type': examType.id,
          'language_code': normalizedLanguage,
          'type': type.id,
          'group_id': groupId,
          'position_in_group': resolvedPosition,
          'text': text,
          'explanation': explanation,
          'visuals_json': '[]',
          'hash': hash,
          'created_at': DateTime.now().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );

      if (questionId == 0) {
        final existing = await txn.query(
          'questions',
          columns: ['id'],
          where: 'hash = ?',
          whereArgs: [hash],
          limit: 1,
        );
        if (existing.isEmpty) return false;
        final existingId = existing.first['id'] as int;
        await txn.update(
          'questions',
          {
            if (groupId != null) 'group_id': groupId,
            'position_in_group': resolvedPosition,
            'explanation': explanation,
            'language_code': normalizedLanguage,
            'visuals_json': '[]',
          },
          where: 'id = ?',
          whereArgs: [existingId],
        );
        if (visuals.isNotEmpty) {
          await _replaceOwnerVisuals(
            txn,
            ownerId: existingId,
            ownerTable: 'question_content_blocks',
            ownerColumn: 'question_id',
            visuals: visuals,
          );
        }
        return true;
      }

      for (final answer in answers) {
        await txn.insert('answer_options', {
          'question_id': questionId,
          'label': answer.label,
          'text': answer.text,
          'is_correct': answer.isCorrect ? 1 : 0,
        });
      }

      if (visuals.isNotEmpty) {
        await _replaceOwnerVisuals(
          txn,
          ownerId: questionId,
          ownerTable: 'question_content_blocks',
          ownerColumn: 'question_id',
          visuals: visuals,
        );
      }
      return true;
    });
  }

  Future<Map<String, Object?>> exportAll() async {
    final db = await _db.database;
    final groupRows = await db.query('question_groups', orderBy: 'id ASC');
    final questionRows = await db.query('questions', orderBy: 'id ASC');
    final groupIds = groupRows.map((row) => row['id'] as int).toList();
    final questionIds = questionRows.map((row) => row['id'] as int).toList();
    final groupVisuals = await _loadVisualsForOwners(
      db,
      ownerIds: groupIds,
      ownerTable: 'group_content_blocks',
      ownerColumn: 'group_id',
    );
    final questionVisuals = await _loadVisualsForOwners(
      db,
      ownerIds: questionIds,
      ownerTable: 'question_content_blocks',
      ownerColumn: 'question_id',
    );

    final groups = groupRows.map((row) {
      final id = row['id'] as int;
      return {
        ...row,
        'visuals': (groupVisuals[id] ?? const [])
            .map((visual) => visual.toMap(includeBytes: true))
            .toList(),
      };
    }).toList();
    final questions = questionRows.map((row) {
      final id = row['id'] as int;
      final normalized = questionVisuals[id] ?? const [];
      return {
        ...row,
        'visuals': normalized.isNotEmpty
            ? normalized.map((visual) => visual.toMap(includeBytes: true)).toList()
            : QuestionVisual.listFromJson(row['visuals_json'] as String?)
                .map((visual) => visual.toMap(includeBytes: true))
                .toList(),
      };
    }).toList();

    return {
      'schema': 'mentorix.v4',
      'storage': 'sqlite-rich-content-multilingual-evi-layout-v2',
      'examLanguages': await db.query('exam_languages', orderBy: 'sort_order ASC'),
      'exportedAt': DateTime.now().toIso8601String(),
      'questionGroups': groups,
      'questions': questions,
      'answerOptions': await db.query(
        'answer_options',
        orderBy: 'question_id ASC, id ASC',
      ),
      'attempts': await db.query('attempts', orderBy: 'started_at DESC'),
      'attemptQuestions': await db.query('attempt_questions'),
      'attemptAnswers': await db.query('attempt_answers'),
      'attemptAnswerOptions': await db.query(
        'attempt_answer_options',
        orderBy: 'attempt_id ASC, question_id ASC, position_index ASC',
      ),
    };
  }

  Future<List<Question>> _hydrateQuestions(
    List<Map<String, Object?>> rows, {
    int? attemptId,
  }) async {
    if (rows.isEmpty) return [];
    final db = await _db.database;
    final ids = rows.map((row) => row['id'] as int).toList();
    final placeholders = List.filled(ids.length, '?').join(',');
    final List<Map<String, Object?>> answerRows;
    if (attemptId == null) {
      answerRows = await db.query(
        'answer_options',
        where: 'question_id IN ($placeholders)',
        whereArgs: ids,
        orderBy: 'question_id ASC, id ASC',
      );
    } else {
      answerRows = await db.rawQuery('''
        SELECT ao.*
        FROM answer_options ao
        LEFT JOIN attempt_answer_options aao
          ON aao.answer_id = ao.id
         AND aao.question_id = ao.question_id
         AND aao.attempt_id = ?
        WHERE ao.question_id IN ($placeholders)
        ORDER BY
          ao.question_id ASC,
          CASE WHEN aao.position_index IS NULL THEN 1 ELSE 0 END ASC,
          aao.position_index ASC,
          ao.id ASC
      ''', [attemptId, ...ids]);
    }

    final answerIds = answerRows.map((row) => row['id'] as int).toList();
    final answerVisuals = await _loadVisualsForOwners(
      db,
      ownerIds: answerIds,
      ownerTable: 'answer_option_content_blocks',
      ownerColumn: 'answer_option_id',
    );
    final answersByQuestion = <int, List<AnswerOption>>{};
    for (final row in answerRows) {
      final base = AnswerOption.fromMap(row);
      final answer = base.copyWith(visuals: answerVisuals[base.id] ?? const []);
      answersByQuestion.putIfAbsent(answer.questionId, () => []).add(answer);
    }

    final groupIds = rows
        .map((row) => row['group_id'])
        .whereType<int>()
        .toSet()
        .toList();
    final normalizedQuestionVisuals = await _loadVisualsForOwners(
      db,
      ownerIds: ids,
      ownerTable: 'question_content_blocks',
      ownerColumn: 'question_id',
    );
    final normalizedGroupVisuals = await _loadVisualsForOwners(
      db,
      ownerIds: groupIds,
      ownerTable: 'group_content_blocks',
      ownerColumn: 'group_id',
    );

    return rows.map((row) {
      final questionId = row['id'] as int;
      final groupId = row['group_id'] as int?;
      final richVisuals = normalizedQuestionVisuals[questionId] ?? const [];
      return Question.fromMap(
        row,
        answersByQuestion[questionId] ?? const [],
        visuals: richVisuals.isNotEmpty
            ? richVisuals
            : QuestionVisual.listFromJson(row['visuals_json'] as String?),
        groupVisuals: groupId == null
            ? const []
            : normalizedGroupVisuals[groupId] ?? const [],
      );
    }).toList();
  }

  Future<Map<int, List<QuestionVisual>>> _loadVisualsForOwners(
    DatabaseExecutor db, {
    required List<int> ownerIds,
    required String ownerTable,
    required String ownerColumn,
  }) async {
    if (ownerIds.isEmpty) return {};
    final placeholders = List.filled(ownerIds.length, '?').join(',');
    final rows = await db.rawQuery('''
      SELECT
        link.$ownerColumn AS owner_id,
        link.position_index,
        block.id AS block_id,
        block.kind,
        block.title,
        block.text_content,
        block.alt_text,
        block.table_id,
        media.mime_type,
        media.file_name,
        media.bytes,
        media.source_uri
      FROM $ownerTable link
      INNER JOIN content_blocks block ON block.id = link.content_block_id
      LEFT JOIN content_media media ON media.id = block.media_id
      WHERE link.$ownerColumn IN ($placeholders)
      ORDER BY link.$ownerColumn ASC, link.position_index ASC
    ''', ownerIds);

    final tableIds = rows.map((row) => row['table_id']).whereType<int>().toSet().toList();
    final tables = await _loadTables(db, tableIds);
    final result = <int, List<QuestionVisual>>{};
    for (final row in rows) {
      final ownerId = row['owner_id'] as int;
      final kind = '${row['kind']}';
      final table = row['table_id'] is int ? tables[row['table_id'] as int] : null;
      final rawBytes = row['bytes'];
      final bytes = rawBytes is Uint8List
          ? rawBytes
          : rawBytes is List<int>
              ? Uint8List.fromList(rawBytes)
              : null;
      final visual = QuestionVisual(
        id: row['block_id'] as int?,
        type: kind,
        title: _nullableText(row['title']),
        value: kind == 'image'
            ? _nullableText(row['source_uri'])
            : _nullableText(row['text_content']),
        altText: _nullableText(row['alt_text']),
        mimeType: _nullableText(row['mime_type']),
        fileName: _nullableText(row['file_name']),
        bytes: bytes,
        headers: table?.headers ?? const [],
        rows: table?.rows ?? const [],
      );
      result.putIfAbsent(ownerId, () => []).add(visual);
    }
    return result;
  }

  Future<Map<int, _LoadedTable>> _loadTables(
    DatabaseExecutor db,
    List<int> tableIds,
  ) async {
    if (tableIds.isEmpty) return {};
    final placeholders = List.filled(tableIds.length, '?').join(',');
    final cells = await db.rawQuery('''
      SELECT table_id, row_index, column_index, text, is_header
      FROM content_table_cells
      WHERE table_id IN ($placeholders)
      ORDER BY table_id ASC, row_index ASC, column_index ASC
    ''', tableIds);

    final byTable = <int, Map<int, List<Map<String, Object?>>>>{};
    for (final cell in cells) {
      final tableId = cell['table_id'] as int;
      final rowIndex = cell['row_index'] as int;
      byTable
          .putIfAbsent(tableId, () => {})
          .putIfAbsent(rowIndex, () => [])
          .add(cell);
    }

    final result = <int, _LoadedTable>{};
    for (final tableId in tableIds) {
      final rowMap = byTable[tableId] ?? <int, List<Map<String, Object?>>>{};
      final headers = <String>[];
      final rows = <List<String>>[];
      final sortedIndexes = rowMap.keys.toList()..sort();
      for (final rowIndex in sortedIndexes) {
        final rowCells = List<Map<String, Object?>>.from(rowMap[rowIndex] ?? const [])
          ..sort((a, b) => (a['column_index'] as int).compareTo(b['column_index'] as int));
        final values = rowCells.map((cell) => '${cell['text'] ?? ''}').toList();
        final isHeader = rowCells.isNotEmpty && rowCells.every((cell) => cell['is_header'] == 1);
        if (isHeader && headers.isEmpty) {
          headers.addAll(values);
        } else {
          rows.add(values);
        }
      }
      result[tableId] = _LoadedTable(headers: headers, rows: rows);
    }
    return result;
  }

  Future<void> _replaceOwnerVisuals(
    Transaction txn, {
    required int ownerId,
    required String ownerTable,
    required String ownerColumn,
    required List<Map<String, Object?>> visuals,
  }) async {
    final oldLinks = await txn.query(
      ownerTable,
      columns: ['content_block_id'],
      where: '$ownerColumn = ?',
      whereArgs: [ownerId],
    );
    await txn.delete(ownerTable, where: '$ownerColumn = ?', whereArgs: [ownerId]);
    for (final link in oldLinks) {
      await txn.delete(
        'content_blocks',
        where: 'id = ?',
        whereArgs: [link['content_block_id']],
      );
    }

    for (var index = 0; index < visuals.length; index++) {
      await _attachVisual(
        txn,
        visual: QuestionVisual.fromMap(visuals[index]),
        ownerId: ownerId,
        ownerTable: ownerTable,
        ownerColumn: ownerColumn,
        position: index,
      );
    }
  }

  Future<void> _attachVisual(
    DatabaseExecutor db, {
    required QuestionVisual visual,
    required int ownerId,
    required String ownerTable,
    required String ownerColumn,
    required int position,
  }) async {
    final kind = _normalizedVisualKind(visual.type);
    int? mediaId;
    int? tableId;
    var textContent = visual.value ?? '';

    if (kind == 'image') {
      mediaId = await _upsertMedia(db, visual);
      textContent = '';
    } else if (kind == 'table') {
      tableId = await _insertTable(db, visual);
      textContent = '';
    }

    final blockId = await db.insert('content_blocks', {
      'kind': kind,
      'title': visual.title ?? '',
      'text_content': textContent,
      'media_id': mediaId,
      'table_id': tableId,
      'alt_text': visual.altText ?? '',
      'created_at': DateTime.now().toIso8601String(),
    });
    await db.insert(ownerTable, {
      ownerColumn: ownerId,
      'content_block_id': blockId,
      'position_index': position,
    });
  }

  Future<int> _upsertMedia(DatabaseExecutor db, QuestionVisual visual) async {
    final bytes = visual.bytes;
    final sourceUri = bytes == null ? visual.value : null;
    if ((bytes == null || bytes.isEmpty) && (sourceUri == null || sourceUri.trim().isEmpty)) {
      throw const FormatException('Зображення повинно містити dataBase64/dataUri або URL/шлях.');
    }

    final digestSource = bytes ?? Uint8List.fromList(utf8.encode(sourceUri!));
    final digest = sha256Hex(digestSource);
    final existing = await db.query(
      'content_media',
      columns: ['id'],
      where: 'sha256 = ?',
      whereArgs: [digest],
      limit: 1,
    );
    if (existing.isNotEmpty) return existing.first['id'] as int;

    return db.insert('content_media', {
      'mime_type': visual.mimeType ?? _guessMimeType(visual.fileName ?? sourceUri ?? ''),
      'file_name': visual.fileName,
      'bytes': bytes,
      'source_uri': sourceUri,
      'sha256': digest,
      'alt_text': visual.altText ?? '',
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<int> _insertTable(DatabaseExecutor db, QuestionVisual visual) async {
    final columnCount = [visual.headers.length, ...visual.rows.map((row) => row.length)]
        .fold<int>(0, (max, value) => value > max ? value : max);
    final rowCount = visual.rows.length + (visual.headers.isEmpty ? 0 : 1);
    final tableId = await db.insert('content_tables', {
      'title': visual.title ?? '',
      'caption': visual.altText ?? '',
      'column_count': columnCount,
      'row_count': rowCount,
      'created_at': DateTime.now().toIso8601String(),
    });

    var rowIndex = 0;
    if (visual.headers.isNotEmpty) {
      for (var column = 0; column < visual.headers.length; column++) {
        await _insertTableCell(
          db,
          tableId: tableId,
          rowIndex: rowIndex,
          columnIndex: column,
          text: visual.headers[column],
          isHeader: true,
        );
      }
      rowIndex++;
    }
    for (final row in visual.rows) {
      for (var column = 0; column < row.length; column++) {
        await _insertTableCell(
          db,
          tableId: tableId,
          rowIndex: rowIndex,
          columnIndex: column,
          text: row[column],
          isHeader: false,
        );
      }
      rowIndex++;
    }
    return tableId;
  }

  Future<void> _insertTableCell(
    DatabaseExecutor db, {
    required int tableId,
    required int rowIndex,
    required int columnIndex,
    required String text,
    required bool isHeader,
  }) {
    return db.insert('content_table_cells', {
      'table_id': tableId,
      'row_index': rowIndex,
      'column_index': columnIndex,
      'text': text,
      'is_header': isHeader ? 1 : 0,
      'row_span': 1,
      'column_span': 1,
      'alignment': 'left',
    });
  }

  String _normalizedVisualKind(String type) {
    const supported = {'text', 'image', 'table', 'formula', 'scheme', 'caption'};
    final normalized = type.trim().toLowerCase();
    return supported.contains(normalized) ? normalized : 'text';
  }

  String _guessMimeType(String source) {
    final lower = source.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.svg')) return 'image/svg+xml';
    return 'image/jpeg';
  }

  String? _nullableText(Object? value) {
    if (value == null) return null;
    final text = '$value'.trim();
    return text.isEmpty ? null : text;
  }

  String _makeQuestionHash({
    required ExamType examType,
    required QuestionType type,
    required String text,
    required List<ImportedAnswer> answers,
    String? languageCode,
  }) {
    final payload = jsonEncode({
      'exam': examType.id,
      'language': EviLanguage.normalizeCode(languageCode),
      'type': type.id,
      'text': text.trim().toLowerCase(),
      'answers': answers
          .map((answer) => {
                'label': answer.label,
                'text': answer.text.trim().toLowerCase(),
                'is_correct': answer.isCorrect,
              })
          .toList(),
    });
    return base64Url.encode(utf8.encode(payload));
  }
}

class ImportedAnswer {
  const ImportedAnswer({
    required this.label,
    required this.text,
    required this.isCorrect,
  });

  final String label;
  final String text;
  final bool isCorrect;
}

class _LoadedTable {
  const _LoadedTable({required this.headers, required this.rows});

  final List<String> headers;
  final List<List<String>> rows;
}
