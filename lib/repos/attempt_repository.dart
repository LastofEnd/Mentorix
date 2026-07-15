import 'dart:math';

import 'package:sqflite/sqflite.dart';

import 'package:mentorix/utils/evi_structure.dart';
import 'package:mentorix/utils/exam_config.dart';
import 'package:mentorix/utils/question_type.dart';
import 'package:mentorix/data/app_database.dart';
import 'package:mentorix/models/attempt.dart';
import 'package:mentorix/models/attempt_answer.dart';

class AttemptRepository {
  AttemptRepository({AppDatabase? db}) : _db = db ?? AppDatabase.instance;

  final AppDatabase _db;

  Future<int> createAttempt({
    required ExamType examType,
    required int durationSeconds,
    AttemptMode mode = AttemptMode.official,
    String? languageCode,
    int? efvvSubjectId,
    String? blueprintVersion,
  }) async {
    final db = await _db.database;
    final normalizedLanguage = examType == ExamType.evi
        ? EviLanguage.normalizeCode(languageCode)
        : null;
    if (examType == ExamType.evi && normalizedLanguage == null) {
      throw const FormatException('Для спроби ЄВІ потрібно вибрати мову.');
    }
    if (examType == ExamType.efvv && efvvSubjectId == null) {
      throw const FormatException('Для спроби ЄФВВ потрібно вибрати предмет.');
    }
    return db.insert('attempts', {
      'exam_type': examType.id,
      'language_code': normalizedLanguage,
      'attempt_mode': mode.id,
      'efvv_subject_id': examType == ExamType.efvv ? efvvSubjectId : null,
      'blueprint_version': examType == ExamType.efvv ? blueprintVersion : null,
      'started_at': DateTime.now().toIso8601String(),
      'duration_seconds': durationSeconds,
      'total_questions': 0,
      'correct_count': 0,
      'score': 0,
      'max_score': 0,
      'is_finished': 0,
    });
  }

  Future<void> setAttemptQuestions(int attemptId, List<int> questionIds) async {
    final db = await _db.database;
    if (questionIds.isEmpty) return;

    await db.transaction((txn) async {
      final placeholders = List.filled(questionIds.length, '?').join(',');
      final rows = await txn.rawQuery('''
        SELECT
          q.id AS question_id,
          q.type AS question_type,
          ao.id AS answer_id
        FROM questions q
        INNER JOIN answer_options ao ON ao.question_id = q.id
        WHERE q.id IN ($placeholders)
        ORDER BY q.id ASC, ao.id ASC
      ''', questionIds);

      final questionTypes = <int, QuestionType>{};
      final answerIdsByQuestion = <int, List<int>>{};
      for (final row in rows) {
        final questionId = row['question_id'] as int;
        questionTypes[questionId] = QuestionType.fromId('${row['question_type']}');
        answerIdsByQuestion
            .putIfAbsent(questionId, () => <int>[])
            .add(row['answer_id'] as int);
      }

      final random = Random();
      final batch = txn.batch();
      for (var i = 0; i < questionIds.length; i++) {
        final questionId = questionIds[i];
        batch.insert('attempt_questions', {
          'attempt_id': attemptId,
          'question_id': questionId,
          'position_index': i,
        });

        final answerIds = List<int>.from(answerIdsByQuestion[questionId] ?? const []);
        if (questionTypes[questionId] != QuestionType.matching && answerIds.length > 1) {
          final originalOrder = List<int>.from(answerIds);
          answerIds.shuffle(random);
          final unchanged = List.generate(
            answerIds.length,
            (index) => answerIds[index] == originalOrder[index],
          ).every((value) => value);
          if (unchanged) {
            answerIds.add(answerIds.removeAt(0));
          }
        }
        for (var position = 0; position < answerIds.length; position++) {
          batch.insert('attempt_answer_options', {
            'attempt_id': attemptId,
            'question_id': questionId,
            'answer_id': answerIds[position],
            'position_index': position,
          });
        }
      }
      await batch.commit(noResult: true);

      await txn.update(
        'attempts',
        {
          'total_questions': questionIds.length,
          'max_score': questionIds.length,
        },
        where: 'id = ?',
        whereArgs: [attemptId],
      );
    });
  }

  Future<void> saveAnswer({
    required int attemptId,
    required int questionId,
    required int answerId,
  }) async {
    final db = await _db.database;
    final answerRows = await db.query(
      'answer_options',
      columns: ['is_correct'],
      where: 'id = ?',
      whereArgs: [answerId],
      limit: 1,
    );

    if (answerRows.isEmpty) {
      throw Exception('Відповідь не знайдена.');
    }

    final isCorrect = (answerRows.first['is_correct'] as int) == 1;

    await db.insert(
      'attempt_answers',
      {
        'attempt_id': attemptId,
        'question_id': questionId,
        'answer_id': answerId,
        'is_correct': isCorrect ? 1 : 0,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Attempt> finishAttempt(int attemptId) async {
    final db = await _db.database;
    final total = SqfliteCompat.firstIntValue(
      await db.rawQuery(
        'SELECT COUNT(*) FROM attempt_questions WHERE attempt_id = ?',
        [attemptId],
      ),
    );
    final correct = SqfliteCompat.firstIntValue(
      await db.rawQuery(
        'SELECT COUNT(*) FROM attempt_answers WHERE attempt_id = ? AND is_correct = 1',
        [attemptId],
      ),
    );

    final totalQuestions = total ?? 0;
    final correctCount = correct ?? 0;

    await db.update(
      'attempts',
      {
        'finished_at': DateTime.now().toIso8601String(),
        'total_questions': totalQuestions,
        'correct_count': correctCount,
        'score': correctCount,
        'max_score': totalQuestions,
        'is_finished': 1,
      },
      where: 'id = ?',
      whereArgs: [attemptId],
    );

    return getAttempt(attemptId);
  }

  Future<Attempt> getAttempt(int attemptId) async {
    final db = await _db.database;
    final rows = await db.rawQuery('''
      SELECT
        a.*,
        s.code AS efvv_subject_code,
        s.title AS efvv_subject_title
      FROM attempts a
      LEFT JOIN efvv_subjects s ON s.id = a.efvv_subject_id
      WHERE a.id = ?
      LIMIT 1
    ''', [attemptId]);
    if (rows.isEmpty) {
      throw Exception('Спробу не знайдено.');
    }
    return Attempt.fromMap(rows.first);
  }

  Future<List<Attempt>> getAttempts(
    ExamType examType, {
    String? languageCode,
    int? efvvSubjectId,
  }) async {
    final db = await _db.database;
    final normalizedLanguage = EviLanguage.normalizeCode(languageCode);
    final where = <String>['a.exam_type = ?', 'a.is_finished = 1'];
    final args = <Object?>[examType.id];
    if (examType == ExamType.evi && normalizedLanguage != null) {
      where.add('a.language_code = ?');
      args.add(normalizedLanguage);
    }
    if (examType == ExamType.efvv && efvvSubjectId != null) {
      where.add('a.efvv_subject_id = ?');
      args.add(efvvSubjectId);
    }
    final rows = await db.rawQuery('''
      SELECT a.*, s.code AS efvv_subject_code, s.title AS efvv_subject_title
      FROM attempts a
      LEFT JOIN efvv_subjects s ON s.id = a.efvv_subject_id
      WHERE ${where.join(' AND ')}
      ORDER BY a.started_at DESC
    ''', args);
    return rows.map(Attempt.fromMap).toList();
  }

  Future<List<Map<String, Object?>>> getEfvvSectionResults(int attemptId) async {
    final db = await _db.database;
    return db.rawQuery('''
      SELECT
        sec.code,
        sec.title,
        COUNT(aq.question_id) AS total,
        SUM(CASE WHEN aa.is_correct = 1 THEN 1 ELSE 0 END) AS correct
      FROM attempt_questions aq
      INNER JOIN questions q ON q.id = aq.question_id
      INNER JOIN efvv_sections sec ON sec.id = q.efvv_section_id
      LEFT JOIN attempt_answers aa
        ON aa.attempt_id = aq.attempt_id AND aa.question_id = aq.question_id
      WHERE aq.attempt_id = ?
      GROUP BY sec.id
      ORDER BY sec.sort_order ASC
    ''', [attemptId]);
  }

  Future<List<Map<String, Object?>>> getEfvvTopicResults(int attemptId) async {
    final db = await _db.database;
    return db.rawQuery('''
      SELECT
        t.code,
        t.title,
        COUNT(aq.question_id) AS total,
        SUM(CASE WHEN aa.is_correct = 1 THEN 1 ELSE 0 END) AS correct
      FROM attempt_questions aq
      INNER JOIN questions q ON q.id = aq.question_id
      INNER JOIN efvv_topics t ON t.id = q.efvv_topic_id
      LEFT JOIN attempt_answers aa
        ON aa.attempt_id = aq.attempt_id AND aa.question_id = aq.question_id
      WHERE aq.attempt_id = ?
      GROUP BY t.id
      ORDER BY t.section_id ASC, t.sort_order ASC
    ''', [attemptId]);
  }

  Future<Map<int, AttemptAnswer>> getAnswersMap(int attemptId) async {
    final db = await _db.database;
    final rows = await db.query(
      'attempt_answers',
      where: 'attempt_id = ?',
      whereArgs: [attemptId],
    );
    return {
      for (final row in rows)
        (row['question_id'] as int): AttemptAnswer.fromMap(row),
    };
  }
}

class SqfliteCompat {
  const SqfliteCompat._();

  static int? firstIntValue(List<Map<String, Object?>> rows) {
    if (rows.isEmpty) return null;
    final value = rows.first.values.first;
    if (value is int) return value;
    return int.tryParse('$value');
  }
}
