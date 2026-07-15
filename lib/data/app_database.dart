import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'package:mentorix/utils/sha256.dart';

import 'package:mentorix/utils/evi_structure.dart';
import 'package:mentorix/utils/efvv_structure.dart';
import 'package:mentorix/utils/exam_config.dart';
import 'package:mentorix/utils/question_type.dart';
import 'package:mentorix/utils/tznk_structure.dart';
import 'package:mentorix/models/question_visual.dart';

typedef PortableDatabaseProgressCallback = void Function(
  int done,
  int total,
  String stage,
);

class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();
  static const int schemaVersion = 10;
  static const String portableSchemaId = 'mentorix.sqlite.v1';

  Database? _db;

  Future<Database> get database async {
    final existing = _db;
    if (existing != null) return existing;
    return init();
  }

  Future<Database> init() async {
    final existing = _db;
    if (existing != null) return existing;

    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, 'mentorix.db');

    _db = await openDatabase(
      path,
      version: schemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onOpen: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
    );

    await _createMetadataTable(_db!);
    await _writeMetadata(_db!);
    await _seedEfvvCatalog(_db!);
    await _migrateLegacyEfvvIt(_db!);
    await _sanitizeLegacyEfvvDemoContent(_db!);
    await _createEfvvIntegrityTriggers(_db!);
    final foreignKeyRows = await _db!.rawQuery('PRAGMA foreign_keys');
    final foreignKeysEnabled = foreignKeyRows.isNotEmpty &&
        (foreignKeyRows.first.values.first as num?)?.toInt() == 1;
    if (!foreignKeysEnabled) {
      throw StateError('SQLite foreign_keys не вдалося увімкнути.');
    }
    await _seedIfEmpty();
    return _db!;
  }

  Future<String> get databaseFilePath async {
    final dbPath = await getDatabasesPath();
    return p.join(dbPath, 'mentorix.db');
  }

  Future<void> close() async {
    final current = _db;
    _db = null;
    if (current != null && current.isOpen) {
      await current.close();
    }
  }

  Future<PortableDatabaseSummary> inspectPortableDatabase(
    String sourcePath, {
    bool requireEmbeddedMedia = false,
  }) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw const FormatException('Файл бази даних не знайдено.');
    }

    final length = await sourceFile.length();
    if (length < 100) {
      throw const FormatException('Файл занадто малий і не є коректною SQLite-базою.');
    }

    final handle = await sourceFile.open();
    try {
      final header = await handle.read(16);
      if (header.length != 16 ||
          ascii.decode(header, allowInvalid: true) != 'SQLite format 3\u0000') {
        throw const FormatException('Обраний файл не є SQLite 3 базою Mentorix.');
      }
    } finally {
      await handle.close();
    }

    Database? imported;
    try {
      imported = await openDatabase(
        sourcePath,
        readOnly: true,
        singleInstance: false,
      );

      final integrityRows = await imported.rawQuery('PRAGMA integrity_check');
      final integrity = integrityRows.isEmpty ? '' : '${integrityRows.first.values.first}';
      if (integrity.toLowerCase() != 'ok') {
        throw FormatException('SQLite integrity_check не пройдено: $integrity');
      }

      final foreignKeyRows = await imported.rawQuery('PRAGMA foreign_key_check');
      if (foreignKeyRows.isNotEmpty) {
        throw FormatException(
          'У базі порушено зовнішні ключі: ${foreignKeyRows.length} записів.',
        );
      }

      final availableTables = (await imported.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      ))
          .map((row) => '${row['name']}')
          .toSet();
      final versionRows = await imported.rawQuery('PRAGMA user_version');
      final version = versionRows.isEmpty
          ? 0
          : (versionRows.first.values.first as num?)?.toInt() ?? 0;
      final requiredTables = <String>{
        'question_groups',
        'questions',
        'answer_options',
        'attempts',
        'attempt_questions',
        'attempt_answers',
        'attempt_answer_options',
        'content_media',
        'content_tables',
        'content_table_cells',
        'content_blocks',
        'group_content_blocks',
        'question_content_blocks',
        if (version >= 10) 'answer_option_content_blocks',
        if (version >= 10) 'efvv_subjects',
        if (version >= 10) 'efvv_sections',
        if (version >= 10) 'efvv_topics',
      };
      final missing = requiredTables.difference(availableTables).toList()..sort();
      if (missing.isNotEmpty) {
        throw FormatException(
          'Це не повна база Mentorix. Відсутні таблиці: ${missing.join(', ')}.',
        );
      }
      if (version < 5) {
        throw FormatException(
          'Застаріла структура БД v$version. Потрібна версія 5 або новіша.',
        );
      }
      if (version > schemaVersion) {
        throw FormatException(
          'БД має новішу структуру v$version, а застосунок підтримує до v$schemaVersion.',
        );
      }
      if (version >= 7) {
        final attemptColumns = (await imported.rawQuery(
          'PRAGMA table_info(attempts)',
        ))
            .map((row) => '${row['name']}')
            .toSet();
        if (!attemptColumns.contains('attempt_mode')) {
          throw const FormatException(
            'БД v7 не містить режиму спроб attempt_mode.',
          );
        }
      }

      if (version >= 8) {
        if (!availableTables.contains('exam_languages')) {
          throw const FormatException(
            'БД v8 не містить довідника мов exam_languages.',
          );
        }
        for (final table in const ['question_groups', 'questions', 'attempts']) {
          final columns = (await imported.rawQuery('PRAGMA table_info($table)'))
              .map((row) => '${row['name']}')
              .toSet();
          if (!columns.contains('language_code')) {
            throw FormatException('БД v8: у таблиці $table відсутній language_code.');
          }
        }
        final invalidGroups = Sqflite.firstIntValue(await imported.rawQuery('''
          SELECT COUNT(*)
          FROM question_groups
          WHERE exam_type = 'evi'
            AND (language_code IS NULL OR language_code NOT IN ('en', 'de', 'fr', 'es'))
        ''')) ?? 0;
        if (invalidGroups > 0) {
          throw FormatException(
            'У базі є $invalidGroups груп ЄВІ без підтримуваної мови.',
          );
        }

        final invalidLanguages = Sqflite.firstIntValue(await imported.rawQuery('''
          SELECT COUNT(*)
          FROM questions q
          LEFT JOIN question_groups g ON g.id = q.group_id
          WHERE q.exam_type = 'evi'
            AND (
              q.language_code NOT IN ('en', 'de', 'fr', 'es')
              OR q.language_code IS NULL
              OR q.group_id IS NULL
              OR g.id IS NULL
              OR g.language_code IS NULL
              OR q.language_code <> g.language_code
            )
        ''')) ?? 0;
        if (invalidLanguages > 0) {
          throw FormatException(
            'У базі є $invalidLanguages питань ЄВІ без коректної мови, групи або з невідповідною мовою групи.',
          );
        }

        final invalidAttempts = Sqflite.firstIntValue(await imported.rawQuery('''
          SELECT COUNT(*)
          FROM attempts
          WHERE exam_type = 'evi'
            AND (language_code IS NULL OR language_code NOT IN ('en', 'de', 'fr', 'es'))
        ''')) ?? 0;
        if (invalidAttempts > 0) {
          throw FormatException(
            'У базі є $invalidAttempts спроб ЄВІ без підтримуваної мови.',
          );
        }
      }

      if (version >= 9) {
        final invalidEviLayouts = await imported.rawQuery('''
          SELECT g.id
          FROM question_groups g
          LEFT JOIN questions q ON q.group_id = g.id
          WHERE g.exam_type = 'evi'
            AND g.task_kind IN (
              'evi_reading_matching',
              'evi_reading_single',
              'evi_language_use_lexis',
              'evi_language_use_grammar'
            )
          GROUP BY g.id
          HAVING
            (g.task_kind = 'evi_reading_matching' AND (
              g.presentation_mode <> 'separate_questions_shared_options'
              OR COUNT(q.id) <> 6
            ))
            OR (g.task_kind = 'evi_reading_single' AND (
              g.presentation_mode <> 'grouped_subquestions'
              OR COUNT(q.id) <> 5
            ))
            OR (g.task_kind = 'evi_language_use_lexis' AND (
              g.presentation_mode <> 'grouped_subquestions'
              OR COUNT(q.id) <> 10
            ))
            OR (g.task_kind = 'evi_language_use_grammar' AND (
              g.presentation_mode <> 'grouped_subquestions'
              OR COUNT(q.id) <> 9
            ))
          LIMIT 20
        ''');
        if (invalidEviLayouts.isNotEmpty) {
          throw const FormatException(
            'БД v9 містить некоректний режим показу або кількість завдань у комплекті ЄВІ.',
          );
        }
      }

      if (version >= 10) {
        const requiredQuestionColumns = <String>{
          'efvv_subject_id', 'efvv_section_id', 'efvv_topic_id',
          'cognitive_level', 'difficulty', 'program_version',
          'source_reference', 'is_active', 'stable_key',
        };
        final questionColumns = (await imported.rawQuery('PRAGMA table_info(questions)'))
            .map((row) => '${row['name']}')
            .toSet();
        final missingQuestionColumns = requiredQuestionColumns.difference(questionColumns);
        if (missingQuestionColumns.isNotEmpty) {
          throw FormatException(
            'БД v10: у questions відсутні поля ${missingQuestionColumns.join(', ')}.',
          );
        }
        final attemptColumns = (await imported.rawQuery('PRAGMA table_info(attempts)'))
            .map((row) => '${row['name']}')
            .toSet();
        for (final column in const ['efvv_subject_id', 'blueprint_version']) {
          if (!attemptColumns.contains(column)) {
            throw FormatException('БД v10: у attempts відсутнє поле $column.');
          }
        }
        final invalidEfvv = Sqflite.firstIntValue(await imported.rawQuery('''
          SELECT COUNT(*)
          FROM questions q
          LEFT JOIN efvv_subjects s ON s.id = q.efvv_subject_id
          LEFT JOIN efvv_sections sec ON sec.id = q.efvv_section_id
          LEFT JOIN efvv_topics t ON t.id = q.efvv_topic_id
          WHERE q.exam_type = 'efvv'
            AND (s.id IS NULL OR sec.id IS NULL OR t.id IS NULL
              OR sec.subject_id <> s.id OR t.section_id <> sec.id)
        ''')) ?? 0;
        if (invalidEfvv > 0) {
          throw FormatException('У базі є $invalidEfvv некоректно класифікованих питань ЄФВВ.');
        }
        final invalidEfvvAnswers = Sqflite.firstIntValue(await imported.rawQuery('''
          SELECT COUNT(*)
          FROM (
            SELECT q.id
            FROM questions q
            LEFT JOIN answer_options a ON a.question_id = q.id
            WHERE q.exam_type = 'efvv'
            GROUP BY q.id
            HAVING COUNT(a.id) <> 4
              OR SUM(CASE WHEN a.is_correct = 1 THEN 1 ELSE 0 END) <> 1
          ) invalid
        ''')) ?? 0;
        if (invalidEfvvAnswers > 0) {
          throw FormatException(
            'У базі є $invalidEfvvAnswers питань ЄФВВ без рівно чотирьох варіантів або однієї правильної відповіді.',
          );
        }
      }

      final invalidQuestionRows = await imported.rawQuery('''
        SELECT q.id
        FROM questions q
        LEFT JOIN answer_options a ON a.question_id = q.id
        GROUP BY q.id
        HAVING COUNT(a.id) < 2
          OR SUM(CASE WHEN a.is_correct = 1 THEN 1 ELSE 0 END) <> 1
        LIMIT 20
      ''');
      if (invalidQuestionRows.isNotEmpty) {
        throw const FormatException(
          'У базі є питання без достатньої кількості варіантів або без правильної відповіді.',
        );
      }

      final invalidImages = Sqflite.firstIntValue(await imported.rawQuery('''
        SELECT COUNT(*)
        FROM content_blocks b
        LEFT JOIN content_media m ON m.id = b.media_id
        WHERE b.kind = 'image'
          AND (
            m.id IS NULL
            OR (m.bytes IS NULL AND (m.source_uri IS NULL OR TRIM(m.source_uri) = ''))
          )
      ''')) ?? 0;
      if (invalidImages > 0) {
        throw FormatException(
          'У базі є $invalidImages зображень без BLOB-даних або джерела.',
        );
      }

      final invalidTables = Sqflite.firstIntValue(await imported.rawQuery('''
        SELECT COUNT(*)
        FROM content_blocks b
        LEFT JOIN content_tables t ON t.id = b.table_id
        WHERE b.kind = 'table' AND t.id IS NULL
      ''')) ?? 0;
      if (invalidTables > 0) {
        throw FormatException('У базі є $invalidTables пошкоджених табличних блоків.');
      }

      final examTypes = (await imported.rawQuery(
        'SELECT DISTINCT exam_type FROM questions',
      ))
          .map((row) => '${row['exam_type']}')
          .toSet();
      const supportedExamTypes = {'evi', 'tznk', 'efvv'};
      final unsupportedExamTypes = examTypes.difference(supportedExamTypes);
      if (unsupportedExamTypes.isNotEmpty) {
        throw FormatException(
          'Непідтримувані типи іспитів: ${unsupportedExamTypes.join(', ')}.',
        );
      }

      Future<int> count(String table) async {
        return Sqflite.firstIntValue(
              await imported!.rawQuery('SELECT COUNT(*) FROM $table'),
            ) ??
            0;
      }

      final mediaWithBytes = Sqflite.firstIntValue(await imported.rawQuery(
            'SELECT COUNT(*) FROM content_media WHERE bytes IS NOT NULL',
          )) ??
          0;
      final externalMedia = Sqflite.firstIntValue(await imported.rawQuery('''
            SELECT COUNT(*)
            FROM content_media
            WHERE bytes IS NULL
              AND source_uri IS NOT NULL
              AND TRIM(source_uri) <> ''
          ''')) ??
          0;

      if (requireEmbeddedMedia && externalMedia > 0) {
        throw FormatException(
          'Портативна БД містить $externalMedia зовнішніх зображень. '
          'Для .mentorixdb усі медіафайли мають бути вбудовані як BLOB.',
        );
      }

      if (version >= 6 && !availableTables.contains('mentorix_metadata')) {
        throw const FormatException(
          'БД v6 не містить таблиці mentorix_metadata.',
        );
      }

      String? schemaId;
      if (availableTables.contains('mentorix_metadata')) {
        final rows = await imported.query(
          'mentorix_metadata',
          columns: ['value'],
          where: 'key = ?',
          whereArgs: ['schema_id'],
          limit: 1,
        );
        if (rows.isNotEmpty) schemaId = '${rows.first['value']}';
        if (version >= 6 && schemaId == null) {
          throw const FormatException(
            'У mentorix_metadata відсутній schema_id.',
          );
        }
        if (schemaId != null && schemaId != portableSchemaId) {
          throw FormatException('Невідомий формат Mentorix: $schemaId.');
        }
      }

      final activeCondition = version >= 10
          ? ' AND COALESCE(q.is_active, 1) = 1'
          : '';
      final tznkQuestions = Sqflite.firstIntValue(
            await imported.rawQuery(
              "SELECT COUNT(*) FROM questions q WHERE q.exam_type = 'tznk'$activeCondition",
            ),
          ) ??
          0;

      final eviQuestionsByLanguage = <String, int>{};
      if (version >= 8) {
        final rows = await imported.rawQuery('''
          SELECT q.language_code AS code, COUNT(*) AS question_count
          FROM questions q
          WHERE q.exam_type = 'evi'$activeCondition
          GROUP BY q.language_code
          ORDER BY q.language_code
        ''');
        for (final row in rows) {
          final code = '${row['code'] ?? 'unknown'}';
          final questionCount = (row['question_count'] as num?)?.toInt() ?? 0;
          if (questionCount > 0) eviQuestionsByLanguage[code] = questionCount;
        }
      } else {
        final legacyEviCount = Sqflite.firstIntValue(
              await imported.rawQuery(
                "SELECT COUNT(*) FROM questions q WHERE q.exam_type = 'evi'",
              ),
            ) ??
            0;
        if (legacyEviCount > 0) {
          eviQuestionsByLanguage['unknown'] = legacyEviCount;
        }
      }

      final efvvQuestionsBySubject = <String, int>{};
      if (version >= 10 && availableTables.contains('efvv_subjects')) {
        final rows = await imported.rawQuery('''
          SELECT s.title AS subject_title, COUNT(q.id) AS question_count
          FROM questions q
          INNER JOIN efvv_subjects s ON s.id = q.efvv_subject_id
          WHERE q.exam_type = 'efvv'$activeCondition
          GROUP BY s.id, s.title
          ORDER BY s.id, s.title
        ''');
        for (final row in rows) {
          final title = '${row['subject_title'] ?? ''}'.trim();
          final questionCount = (row['question_count'] as num?)?.toInt() ?? 0;
          if (title.isNotEmpty && questionCount > 0) {
            efvvQuestionsBySubject[title] = questionCount;
          }
        }
      } else {
        final legacyEfvvCount = Sqflite.firstIntValue(
              await imported.rawQuery(
                "SELECT COUNT(*) FROM questions q WHERE q.exam_type = 'efvv'",
              ),
            ) ??
            0;
        if (legacyEfvvCount > 0) {
          efvvQuestionsBySubject['ЄФВВ'] = legacyEfvvCount;
        }
      }

      return PortableDatabaseSummary(
        schemaVersion: version,
        schemaId: schemaId,
        fileBytes: length,
        groups: await count('question_groups'),
        questions: await count('questions'),
        answers: await count('answer_options'),
        media: await count('content_media'),
        embeddedMedia: mediaWithBytes,
        externalMedia: externalMedia,
        tables: await count('content_tables'),
        tableCells: await count('content_table_cells'),
        contentBlocks: await count('content_blocks'),
        attempts: await count('attempts'),
        tznkQuestions: tznkQuestions,
        eviQuestionsByLanguage: eviQuestionsByLanguage,
        efvvQuestionsBySubject: efvvQuestionsBySubject,
      );
    } on DatabaseException catch (error) {
      throw FormatException('Не вдалося прочитати SQLite-базу: $error');
    } finally {
      if (imported != null && imported.isOpen) {
        await imported.close();
      }
    }
  }

  Future<PortableDatabaseSummary> exportPortableDatabase(
    String destinationPath,
  ) async {
    final sourcePath = await databaseFilePath;
    if (p.normalize(sourcePath) == p.normalize(destinationPath)) {
      throw FileSystemException(
        'Не можна експортувати БД поверх робочого файла.',
      );
    }

    final current = await database;
    await _writeMetadata(
      current,
      exportedAt: DateTime.now().toUtc().toIso8601String(),
    );
    try {
      await current.rawQuery('PRAGMA wal_checkpoint(FULL)');
    } catch (_) {}

    await close();
    final destination = File(destinationPath);
    final partial = File('$destinationPath.part');
    try {
      if (await partial.exists()) await partial.delete();
      await partial.parent.create(recursive: true);
      await File(sourcePath).copy(partial.path);
      final summary = await inspectPortableDatabase(
        partial.path,
        requireEmbeddedMedia: true,
      );
      if (await destination.exists()) await destination.delete();
      try {
        await partial.rename(destination.path);
      } on FileSystemException {
        await partial.copy(destination.path);
        await partial.delete();
      }
      return summary;
    } finally {
      if (await partial.exists()) await partial.delete();
      await init();
    }
  }

  Future<PortableDatabaseSummary> importPortableDatabase(
    String sourcePath, {
    PortableDatabaseProgressCallback? onProgress,
  }) async {
    final sourceSummary = await inspectPortableDatabase(
      sourcePath,
      requireEmbeddedMedia: true,
    );
    if (sourceSummary.questions == 0) {
      throw const FormatException('База не містить жодного питання.');
    }

    await _validatePortableQuestionBank(
      sourcePath,
      totalQuestions: sourceSummary.questions,
      onProgress: onProgress,
    );

    final total = sourceSummary.questions;
    final targetPath = await databaseFilePath;
    final target = File(targetPath);
    final incoming = File('$targetPath.importing');
    final backup = File('$targetPath.before_import');

    var backupReady = false;
    var targetReplaced = false;
    await close();
    try {
      onProgress?.call(total, total, 'Створення резервної копії');
      for (final suffix in ['-wal', '-shm', '-journal']) {
        final stale = File('$targetPath$suffix');
        if (await stale.exists()) await stale.delete();
      }
      if (await incoming.exists()) await incoming.delete();
      if (await backup.exists()) await backup.delete();

      if (await target.exists()) {
        await target.copy(backup.path);
        backupReady = true;
      }

      onProgress?.call(total, total, 'Копіювання перевіреної бази');
      await File(sourcePath).copy(incoming.path);
      await inspectPortableDatabase(
        incoming.path,
        requireEmbeddedMedia: true,
      );
      if (await target.exists()) await target.delete();
      await incoming.rename(target.path);
      targetReplaced = true;

      onProgress?.call(total, total, 'Відкриття імпортованої бази');
      await init();
      final importedSummary = await inspectPortableDatabase(
        target.path,
        requireEmbeddedMedia: true,
      );
      if (await backup.exists()) await backup.delete();
      onProgress?.call(total, total, 'Імпорт завершено');
      return importedSummary;
    } catch (_) {
      await close();
      if (await incoming.exists()) await incoming.delete();
      if (backupReady && await backup.exists()) {
        if (await target.exists()) await target.delete();
        await backup.rename(target.path);
      } else {
        if (await backup.exists()) await backup.delete();
        if (targetReplaced && await target.exists()) await target.delete();
      }
      await init();
      rethrow;
    }
  }

  Future<void> _validatePortableQuestionBank(
    String sourcePath, {
    required int totalQuestions,
    PortableDatabaseProgressCallback? onProgress,
  }) async {
    Database? imported;
    try {
      imported = await openDatabase(
        sourcePath,
        readOnly: true,
        singleInstance: false,
      );
      final rows = await imported.rawQuery('''
        SELECT
          q.id,
          q.exam_type,
          q.text,
          COUNT(a.id) AS option_count,
          SUM(CASE WHEN a.is_correct = 1 THEN 1 ELSE 0 END) AS correct_count
        FROM questions q
        LEFT JOIN answer_options a ON a.question_id = q.id
        GROUP BY q.id, q.exam_type, q.text
        ORDER BY q.id
      ''');
      if (rows.length != totalQuestions) {
        throw FormatException(
          'Кількість питань змінилася під час перевірки: '
          '${rows.length} замість $totalQuestions.',
        );
      }

      onProgress?.call(0, totalQuestions, 'Перевірка всіх питань');
      for (var index = 0; index < rows.length; index++) {
        final row = rows[index];
        final id = (row['id'] as num?)?.toInt() ?? 0;
        final examType = '${row['exam_type'] ?? ''}';
        final text = '${row['text'] ?? ''}'.trim();
        final optionCount = (row['option_count'] as num?)?.toInt() ?? 0;
        final correctCount = (row['correct_count'] as num?)?.toInt() ?? 0;

        if (id <= 0 || text.isEmpty) {
          throw FormatException('Питання №$id має порожній або невалідний текст.');
        }
        if (optionCount == 0) {
          throw FormatException('Питання №$id не має варіантів відповіді.');
        }
        if (examType == 'efvv' && (optionCount != 4 || correctCount != 1)) {
          throw FormatException(
            'Питання ЄФВВ №$id повинно мати 4 варіанти й одну правильну відповідь.',
          );
        }

        final done = index + 1;
        if (done == totalQuestions || done % 25 == 0) {
          onProgress?.call(done, totalQuestions, 'Перевірка всіх питань');
          await Future<void>.delayed(Duration.zero);
        }
      }
    } finally {
      if (imported != null && imported.isOpen) {
        await imported.close();
      }
    }
  }

  Future<void> _createMetadataTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS mentorix_metadata (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
  }

  Future<void> _writeMetadata(
    DatabaseExecutor db, {
    String? exportedAt,
  }) async {
    await db.execute('PRAGMA application_id = 1297371736');
    final now = DateTime.now().toUtc().toIso8601String();
    final values = <String, String>{
      'schema_id': portableSchemaId,
      'schema_version': '$schemaVersion',
      'storage': 'sqlite-rich-content-efvv-2026-v10',
      'media_storage': 'blob-or-source-uri',
      'portable_media_requirement': 'embedded-blob',
      'updated_at': now,
      if (exportedAt != null) 'exported_at': exportedAt,
    };
    for (final entry in values.entries) {
      await db.insert(
        'mentorix_metadata',
        {'key': entry.key, 'value': entry.value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<void> _createExamLanguagesTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS exam_languages (
        code TEXT PRIMARY KEY,
        title_uk TEXT NOT NULL,
        native_title TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        is_official INTEGER NOT NULL DEFAULT 1
      )
    ''');
    for (var index = 0; index < EviLanguage.values.length; index++) {
      final language = EviLanguage.values[index];
      await db.insert(
        'exam_languages',
        {
          'code': language.code,
          'title_uk': language.titleUk,
          'native_title': language.nativeTitle,
          'sort_order': index,
          'is_official': 1,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }


  Future<void> _createEfvvTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS efvv_subjects (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        title TEXT NOT NULL,
        short_title TEXT NOT NULL,
        program_year INTEGER NOT NULL,
        question_count INTEGER NOT NULL DEFAULT 140,
        duration_seconds INTEGER NOT NULL DEFAULT 10800,
        minimum_raw_score INTEGER,
        option_count INTEGER NOT NULL DEFAULT 4,
        is_enabled INTEGER NOT NULL DEFAULT 1,
        source_title TEXT NOT NULL,
        source_url TEXT NOT NULL,
        blueprint_version TEXT NOT NULL UNIQUE,
        selection_strategy TEXT NOT NULL DEFAULT 'weight_ranges'
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS efvv_sections (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        subject_id INTEGER NOT NULL,
        parent_section_id INTEGER,
        code TEXT NOT NULL,
        title TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        weight_min REAL,
        weight_max REAL,
        fixed_question_count INTEGER,
        sort_order INTEGER NOT NULL DEFAULT 0,
        UNIQUE(subject_id, code),
        FOREIGN KEY(subject_id) REFERENCES efvv_subjects(id) ON DELETE CASCADE,
        FOREIGN KEY(parent_section_id) REFERENCES efvv_sections(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS efvv_topics (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        section_id INTEGER NOT NULL,
        parent_topic_id INTEGER,
        code TEXT NOT NULL,
        title TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        weight_min REAL,
        weight_max REAL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        UNIQUE(section_id, code),
        FOREIGN KEY(section_id) REFERENCES efvv_sections(id) ON DELETE CASCADE,
        FOREIGN KEY(parent_topic_id) REFERENCES efvv_topics(id) ON DELETE CASCADE
      )
    ''');
  }

  Future<void> _seedEfvvCatalog(DatabaseExecutor db) async {
    await _createEfvvTables(db);
    for (final subject in EfvvStructure.subjects) {
      final subjectValues = <String, Object?>{
        'code': subject.code,
        'title': subject.title,
        'short_title': subject.shortTitle,
        'program_year': subject.programYear,
        'question_count': subject.questionCount,
        'duration_seconds': subject.durationSeconds,
        'minimum_raw_score': null,
        'option_count': subject.optionCount,
        'is_enabled': 1,
        'source_title': subject.sourceTitle,
        'source_url': subject.sourceUrl,
        'blueprint_version': subject.blueprintVersion,
        'selection_strategy': subject.selectionStrategy,
      };
      await db.insert(
        'efvv_subjects',
        subjectValues,
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      await db.update(
        'efvv_subjects',
        Map<String, Object?>.from(subjectValues)..remove('code'),
        where: 'code = ?',
        whereArgs: [subject.code],
      );
      final subjectRows = await db.query(
        'efvv_subjects',
        columns: ['id'],
        where: 'code = ?',
        whereArgs: [subject.code],
        limit: 1,
      );
      final subjectId = subjectRows.first['id'] as int;
      for (final section in subject.sections) {
        final sectionValues = <String, Object?>{
          'subject_id': subjectId,
          'parent_section_id': null,
          'code': section.code,
          'title': section.title,
          'description': section.description,
          'weight_min': section.weightMin,
          'weight_max': section.weightMax,
          'fixed_question_count': null,
          'sort_order': section.sortOrder,
        };
        await db.insert(
          'efvv_sections',
          sectionValues,
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        await db.update(
          'efvv_sections',
          Map<String, Object?>.from(sectionValues)
            ..remove('subject_id')
            ..remove('code'),
          where: 'subject_id = ? AND code = ?',
          whereArgs: [subjectId, section.code],
        );
        final sectionRows = await db.query(
          'efvv_sections',
          columns: ['id'],
          where: 'subject_id = ? AND code = ?',
          whereArgs: [subjectId, section.code],
          limit: 1,
        );
        final sectionId = sectionRows.first['id'] as int;
        for (final topic in section.topics) {
          final topicValues = <String, Object?>{
            'section_id': sectionId,
            'parent_topic_id': null,
            'code': topic.code,
            'title': topic.title,
            'description': topic.description,
            'weight_min': null,
            'weight_max': null,
            'sort_order': topic.sortOrder,
          };
          await db.insert(
            'efvv_topics',
            topicValues,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          await db.update(
            'efvv_topics',
            Map<String, Object?>.from(topicValues)
              ..remove('section_id')
              ..remove('code'),
            where: 'section_id = ? AND code = ?',
            whereArgs: [sectionId, topic.code],
          );
        }
      }
    }
  }

  Future<void> _upgradeToVersion10(Database db) async {
    await _createEfvvTables(db);
    await _addColumnIfMissing(db, table: 'questions', column: 'stable_key', sql: 'ALTER TABLE questions ADD COLUMN stable_key TEXT');
    await _addColumnIfMissing(db, table: 'questions', column: 'efvv_subject_id', sql: 'ALTER TABLE questions ADD COLUMN efvv_subject_id INTEGER REFERENCES efvv_subjects(id) ON DELETE RESTRICT');
    await _addColumnIfMissing(db, table: 'questions', column: 'efvv_section_id', sql: 'ALTER TABLE questions ADD COLUMN efvv_section_id INTEGER REFERENCES efvv_sections(id) ON DELETE RESTRICT');
    await _addColumnIfMissing(db, table: 'questions', column: 'efvv_topic_id', sql: 'ALTER TABLE questions ADD COLUMN efvv_topic_id INTEGER REFERENCES efvv_topics(id) ON DELETE RESTRICT');
    await _addColumnIfMissing(db, table: 'questions', column: 'cognitive_level', sql: 'ALTER TABLE questions ADD COLUMN cognitive_level TEXT');
    await _addColumnIfMissing(db, table: 'questions', column: 'difficulty', sql: 'ALTER TABLE questions ADD COLUMN difficulty TEXT');
    await _addColumnIfMissing(db, table: 'questions', column: 'program_version', sql: 'ALTER TABLE questions ADD COLUMN program_version TEXT');
    await _addColumnIfMissing(db, table: 'questions', column: 'source_reference', sql: 'ALTER TABLE questions ADD COLUMN source_reference TEXT');
    await _addColumnIfMissing(db, table: 'questions', column: 'is_active', sql: 'ALTER TABLE questions ADD COLUMN is_active INTEGER NOT NULL DEFAULT 1');
    await _addColumnIfMissing(db, table: 'attempts', column: 'efvv_subject_id', sql: 'ALTER TABLE attempts ADD COLUMN efvv_subject_id INTEGER REFERENCES efvv_subjects(id) ON DELETE RESTRICT');
    await _addColumnIfMissing(db, table: 'attempts', column: 'blueprint_version', sql: 'ALTER TABLE attempts ADD COLUMN blueprint_version TEXT');
    await _createRichContentTables(db);
    await _createRichContentTriggers(db);
    await _seedEfvvCatalog(db);
    await _migrateLegacyEfvvIt(db);
    await _createEfvvIntegrityTriggers(db);
    await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_questions_stable_key ON questions(stable_key) WHERE stable_key IS NOT NULL');
    await _createIndexes(db);
  }

  Future<void> _migrateLegacyEfvvIt(DatabaseExecutor db) async {
    final questionColumns = (await db.rawQuery('PRAGMA table_info(questions)')).map((row) => '${row['name']}').toSet();
    if (!questionColumns.contains('efvv_subject_id')) return;
    final subjectRows = await db.query('efvv_subjects', columns: ['id', 'blueprint_version'], where: 'code = ?', whereArgs: ['information_technology'], limit: 1);
    if (subjectRows.isEmpty) return;
    final subjectId = subjectRows.first['id'] as int;
    final blueprintVersion = '${subjectRows.first['blueprint_version']}';
    final sectionRows = await db.query('efvv_sections', columns: ['id', 'code'], where: 'subject_id = ?', whereArgs: [subjectId]);
    final sectionIds = {for (final row in sectionRows) '${row['code']}': row['id'] as int};
    final legacyMap = <String, String>{
      'efvv_v10_topic_01_algorithms_complexity': 'it_algorithms',
      'efvv_v10_topic_02_computer_architecture': 'it_architecture',
      'efvv_v10_topic_03_databases_data_warehouses': 'it_databases',
      'efvv_v10_topic_04_systems_software_engineering': 'it_software_engineering',
      'efvv_v10_topic_05_cybersecurity_information_protection': 'it_cybersecurity',
      'efvv_v10_topic_06_math_in_it': 'it_math',
      'efvv_v10_topic_07_networks_data_exchange': 'it_networks',
      'efvv_v10_topic_08_operating_systems': 'it_operating_systems',
      'efvv_v10_topic_09_programming_languages': 'it_programming',
      'efvv_v10_topic_10_artificial_intelligence': 'it_ai',
    };
    final rows = await db.rawQuery('''
      SELECT q.id, COALESCE(g.task_kind, '') AS task_kind
      FROM questions q
      LEFT JOIN question_groups g ON g.id = q.group_id
      WHERE q.exam_type = 'efvv' AND q.efvv_subject_id IS NULL
    ''');
    for (final row in rows) {
      final sectionCode = legacyMap['${row['task_kind']}'] ?? 'it_algorithms';
      final sectionId = sectionIds[sectionCode] ?? sectionIds.values.first;
      final topicRows = await db.query('efvv_topics', columns: ['id'], where: 'section_id = ?', whereArgs: [sectionId], orderBy: 'sort_order ASC', limit: 1);
      await db.update(
        'questions',
        {
          'efvv_subject_id': subjectId,
          'efvv_section_id': sectionId,
          'efvv_topic_id': topicRows.first['id'],
          'program_version': '2025',
          'source_reference': 'Міграція старого банку EFVV IT',
          'is_active': 1,
          'stable_key': 'legacy_efvv_it_${row['id']}',
        },
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
    final attemptColumns = (await db.rawQuery('PRAGMA table_info(attempts)')).map((row) => '${row['name']}').toSet();
    if (attemptColumns.contains('efvv_subject_id')) {
      await db.rawUpdate('''
        UPDATE attempts
        SET efvv_subject_id = ?, blueprint_version = COALESCE(blueprint_version, ?)
        WHERE exam_type = 'efvv' AND efvv_subject_id IS NULL
      ''', [subjectId, blueprintVersion]);
    }
  }

  Future<void> _sanitizeLegacyEfvvDemoContent(Database db) async {
    await db.transaction((txn) async {
      final rows = await txn.rawQuery('''
        SELECT id, text, explanation
        FROM questions
        WHERE exam_type = 'efvv'
          AND stable_key LIKE 'efvv_demo_v24:%'
          AND (
            instr(text, 'Демонстраційний варіант') > 0
            OR instr(text, '№') > 0
            OR instr(explanation, 'Демонстраційне питання') > 0
          )
      ''');
      if (rows.isEmpty) return;

      final ids = rows.map((row) => row['id'] as int).toList(growable: false);
      for (var offset = 0; offset < ids.length; offset += 400) {
        final end = (offset + 400).clamp(0, ids.length).toInt();
        final chunk = ids.sublist(offset, end);
        final placeholders = List.filled(chunk.length, '?').join(',');
        await txn.rawDelete(
          'DELETE FROM question_content_blocks '
          'WHERE question_id IN ($placeholders)',
          chunk,
        );
        await txn.rawDelete(
          'DELETE FROM answer_option_content_blocks '
          'WHERE answer_option_id IN ('
          'SELECT id FROM answer_options WHERE question_id IN ($placeholders)'
          ')',
          chunk,
        );
      }

      final numberPattern = RegExp(r'\s*№\s*\d+');
      final demoSuffixPattern = RegExp(
        r'\s*Демонстраційний варіант\s*№\s*\d+\s*\.?\s*$',
        caseSensitive: false,
      );
      final extraSpacesPattern = RegExp(r'\s{2,}');
      final spacesBeforePunctuationPattern = RegExp(r'\s+([,.;:!?])');

      final batch = txn.batch();
      for (final row in rows) {
        var text = '${row['text'] ?? ''}'
            .replaceAll(demoSuffixPattern, '')
            .replaceAll(numberPattern, '')
            .replaceAllMapped(
              spacesBeforePunctuationPattern,
              (match) => match.group(1) ?? '',
            )
            .replaceAll(extraSpacesPattern, ' ')
            .trim();
        if (text.endsWith('..')) {
          text = text.substring(0, text.length - 1);
        }

        final explanation = '${row['explanation'] ?? ''}'
            .replaceFirst('Демонстраційне питання', 'Питання')
            .replaceAll(
              ' Текст синтетичний і не є матеріалом офіційного тесту.',
              '',
            )
            .trim();

        batch.update(
          'questions',
          {
            'group_id': null,
            'position_in_group': 0,
            'text': text,
            'explanation': explanation,
          },
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
      await batch.commit(noResult: true);

      await txn.rawDelete('''
        DELETE FROM question_groups
        WHERE exam_type = 'efvv'
          AND NOT EXISTS (
            SELECT 1 FROM questions q WHERE q.group_id = question_groups.id
          )
      ''');
    });
  }

  Future<void> _onCreate(Database db, int version) async {
    await _createExamLanguagesTable(db);
    await _createEfvvTables(db);
    await db.execute('''
      CREATE TABLE question_groups (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        exam_type TEXT NOT NULL,
        language_code TEXT,
        type TEXT NOT NULL,
        task_kind TEXT NOT NULL DEFAULT '',
        component TEXT NOT NULL DEFAULT '',
        presentation_mode TEXT NOT NULL DEFAULT 'single_question',
        instructions TEXT NOT NULL DEFAULT '',
        source_note TEXT NOT NULL DEFAULT '',
        title TEXT NOT NULL,
        passage TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE questions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        exam_type TEXT NOT NULL,
        language_code TEXT,
        type TEXT NOT NULL,
        group_id INTEGER,
        position_in_group INTEGER NOT NULL DEFAULT 0,
        text TEXT NOT NULL,
        explanation TEXT NOT NULL,
        visuals_json TEXT NOT NULL DEFAULT '[]',
        hash TEXT NOT NULL UNIQUE,
        stable_key TEXT UNIQUE,
        efvv_subject_id INTEGER,
        efvv_section_id INTEGER,
        efvv_topic_id INTEGER,
        cognitive_level TEXT,
        difficulty TEXT,
        program_version TEXT,
        source_reference TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        FOREIGN KEY(group_id) REFERENCES question_groups(id) ON DELETE CASCADE,
        FOREIGN KEY(efvv_subject_id) REFERENCES efvv_subjects(id) ON DELETE RESTRICT,
        FOREIGN KEY(efvv_section_id) REFERENCES efvv_sections(id) ON DELETE RESTRICT,
        FOREIGN KEY(efvv_topic_id) REFERENCES efvv_topics(id) ON DELETE RESTRICT
      )
    ''');

    await db.execute('''
      CREATE TABLE answer_options (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        question_id INTEGER NOT NULL,
        label TEXT NOT NULL,
        text TEXT NOT NULL,
        is_correct INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY(question_id) REFERENCES questions(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE attempts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        exam_type TEXT NOT NULL,
        language_code TEXT,
        attempt_mode TEXT NOT NULL DEFAULT 'official',
        efvv_subject_id INTEGER,
        blueprint_version TEXT,
        started_at TEXT NOT NULL,
        finished_at TEXT,
        duration_seconds INTEGER NOT NULL,
        total_questions INTEGER NOT NULL DEFAULT 0,
        correct_count INTEGER NOT NULL DEFAULT 0,
        score INTEGER NOT NULL DEFAULT 0,
        max_score INTEGER NOT NULL DEFAULT 0,
        is_finished INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY(efvv_subject_id) REFERENCES efvv_subjects(id) ON DELETE RESTRICT
      )
    ''');

    await db.execute('''
      CREATE TABLE attempt_questions (
        attempt_id INTEGER NOT NULL,
        question_id INTEGER NOT NULL,
        position_index INTEGER NOT NULL,
        PRIMARY KEY(attempt_id, question_id),
        FOREIGN KEY(attempt_id) REFERENCES attempts(id) ON DELETE CASCADE,
        FOREIGN KEY(question_id) REFERENCES questions(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE attempt_answers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        attempt_id INTEGER NOT NULL,
        question_id INTEGER NOT NULL,
        answer_id INTEGER NOT NULL,
        is_correct INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        UNIQUE(attempt_id, question_id),
        FOREIGN KEY(attempt_id) REFERENCES attempts(id) ON DELETE CASCADE,
        FOREIGN KEY(question_id) REFERENCES questions(id) ON DELETE CASCADE,
        FOREIGN KEY(answer_id) REFERENCES answer_options(id) ON DELETE CASCADE
      )
    ''');

    await _createAttemptAnswerOrderTable(db);
    await _createRichContentTables(db);
    await _createRichContentTriggers(db);
    await _createEviLanguageTriggers(db);
    await _createEfvvIntegrityTriggers(db);
    await _createIndexes(db);
    await _createMetadataTable(db);
    await _writeMetadata(db);
  }

  Future<void> _createAttemptAnswerOrderTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS attempt_answer_options (
        attempt_id INTEGER NOT NULL,
        question_id INTEGER NOT NULL,
        answer_id INTEGER NOT NULL,
        position_index INTEGER NOT NULL,
        PRIMARY KEY(attempt_id, question_id, position_index),
        UNIQUE(attempt_id, question_id, answer_id),
        FOREIGN KEY(attempt_id) REFERENCES attempts(id) ON DELETE CASCADE,
        FOREIGN KEY(question_id) REFERENCES questions(id) ON DELETE CASCADE,
        FOREIGN KEY(answer_id) REFERENCES answer_options(id) ON DELETE CASCADE
      )
    ''');
  }

  Future<void> _createRichContentTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS content_media (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        mime_type TEXT NOT NULL,
        file_name TEXT,
        bytes BLOB,
        source_uri TEXT,
        sha256 TEXT NOT NULL UNIQUE,
        width INTEGER,
        height INTEGER,
        alt_text TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        CHECK (bytes IS NOT NULL OR source_uri IS NOT NULL)
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS content_tables (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL DEFAULT '',
        caption TEXT NOT NULL DEFAULT '',
        column_count INTEGER NOT NULL DEFAULT 0,
        row_count INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS content_table_cells (
        table_id INTEGER NOT NULL,
        row_index INTEGER NOT NULL,
        column_index INTEGER NOT NULL,
        text TEXT NOT NULL DEFAULT '',
        is_header INTEGER NOT NULL DEFAULT 0,
        row_span INTEGER NOT NULL DEFAULT 1,
        column_span INTEGER NOT NULL DEFAULT 1,
        alignment TEXT NOT NULL DEFAULT 'left',
        PRIMARY KEY(table_id, row_index, column_index),
        FOREIGN KEY(table_id) REFERENCES content_tables(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS content_blocks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        kind TEXT NOT NULL,
        title TEXT NOT NULL DEFAULT '',
        text_content TEXT NOT NULL DEFAULT '',
        media_id INTEGER,
        table_id INTEGER,
        alt_text TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        CHECK (kind IN ('text', 'image', 'table', 'formula', 'scheme', 'caption')),
        FOREIGN KEY(media_id) REFERENCES content_media(id) ON DELETE RESTRICT,
        FOREIGN KEY(table_id) REFERENCES content_tables(id) ON DELETE RESTRICT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS group_content_blocks (
        group_id INTEGER NOT NULL,
        content_block_id INTEGER NOT NULL,
        position_index INTEGER NOT NULL,
        PRIMARY KEY(group_id, position_index),
        UNIQUE(group_id, content_block_id),
        FOREIGN KEY(group_id) REFERENCES question_groups(id) ON DELETE CASCADE,
        FOREIGN KEY(content_block_id) REFERENCES content_blocks(id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS question_content_blocks (
        question_id INTEGER NOT NULL,
        content_block_id INTEGER NOT NULL,
        position_index INTEGER NOT NULL,
        PRIMARY KEY(question_id, position_index),
        UNIQUE(question_id, content_block_id),
        FOREIGN KEY(question_id) REFERENCES questions(id) ON DELETE CASCADE,
        FOREIGN KEY(content_block_id) REFERENCES content_blocks(id) ON DELETE CASCADE
      )
    ''');


    await db.execute('''
      CREATE TABLE IF NOT EXISTS answer_option_content_blocks (
        answer_option_id INTEGER NOT NULL,
        content_block_id INTEGER NOT NULL,
        position_index INTEGER NOT NULL,
        PRIMARY KEY(answer_option_id, position_index),
        UNIQUE(answer_option_id, content_block_id),
        FOREIGN KEY(answer_option_id) REFERENCES answer_options(id) ON DELETE CASCADE,
        FOREIGN KEY(content_block_id) REFERENCES content_blocks(id) ON DELETE CASCADE
      )
    ''');
  }

  Future<void> _createRichContentTriggers(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_question_delete_content
      BEFORE DELETE ON questions
      BEGIN
        DELETE FROM content_blocks
        WHERE id IN (
          SELECT content_block_id
          FROM question_content_blocks
          WHERE question_id = OLD.id
        );
      END
    ''');

    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_answer_option_delete_content
      BEFORE DELETE ON answer_options
      BEGIN
        DELETE FROM content_blocks
        WHERE id IN (
          SELECT content_block_id
          FROM answer_option_content_blocks
          WHERE answer_option_id = OLD.id
        );
      END
    ''');

    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_group_delete_content
      BEFORE DELETE ON question_groups
      BEGIN
        DELETE FROM content_blocks
        WHERE id IN (
          SELECT content_block_id
          FROM group_content_blocks
          WHERE group_id = OLD.id
        );
        DELETE FROM content_blocks
        WHERE id IN (
          SELECT qcb.content_block_id
          FROM question_content_blocks qcb
          INNER JOIN questions q ON q.id = qcb.question_id
          WHERE q.group_id = OLD.id
        );
      END
    ''');

    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_content_block_delete_table
      AFTER DELETE ON content_blocks
      WHEN OLD.table_id IS NOT NULL
      BEGIN
        DELETE FROM content_tables
        WHERE id = OLD.table_id
          AND NOT EXISTS (
            SELECT 1 FROM content_blocks WHERE table_id = OLD.table_id
          );
      END
    ''');

    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_content_block_delete_media
      AFTER DELETE ON content_blocks
      WHEN OLD.media_id IS NOT NULL
      BEGIN
        DELETE FROM content_media
        WHERE id = OLD.media_id
          AND NOT EXISTS (
            SELECT 1 FROM content_blocks WHERE media_id = OLD.media_id
          );
      END
    ''');
  }

  Future<void> _createEviLanguageTriggers(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_evi_group_language_insert
      BEFORE INSERT ON question_groups
      WHEN NEW.exam_type = 'evi'
       AND (NEW.language_code IS NULL OR NEW.language_code NOT IN ('en', 'de', 'fr', 'es'))
      BEGIN
        SELECT RAISE(ABORT, 'EVI group requires a supported language_code');
      END
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_evi_group_language_update
      BEFORE UPDATE OF exam_type, language_code ON question_groups
      WHEN NEW.exam_type = 'evi'
       AND (
         NEW.language_code IS NULL
         OR NEW.language_code NOT IN ('en', 'de', 'fr', 'es')
         OR EXISTS (
           SELECT 1 FROM questions q
           WHERE q.group_id = NEW.id
             AND q.language_code <> NEW.language_code
         )
       )
      BEGIN
        SELECT RAISE(ABORT, 'EVI group language must be supported and match its questions');
      END
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_evi_question_language_insert
      BEFORE INSERT ON questions
      WHEN NEW.exam_type = 'evi'
       AND (
         NEW.language_code IS NULL
         OR NEW.language_code NOT IN ('en', 'de', 'fr', 'es')
         OR NEW.group_id IS NULL
         OR NOT EXISTS (
           SELECT 1 FROM question_groups g
           WHERE g.id = NEW.group_id
             AND g.exam_type = 'evi'
             AND g.language_code = NEW.language_code
         )
       )
      BEGIN
        SELECT RAISE(ABORT, 'EVI question language must match its group');
      END
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_evi_question_language_update
      BEFORE UPDATE OF exam_type, language_code, group_id ON questions
      WHEN NEW.exam_type = 'evi'
       AND (
         NEW.language_code IS NULL
         OR NEW.language_code NOT IN ('en', 'de', 'fr', 'es')
         OR NEW.group_id IS NULL
         OR NOT EXISTS (
           SELECT 1 FROM question_groups g
           WHERE g.id = NEW.group_id
             AND g.exam_type = 'evi'
             AND g.language_code = NEW.language_code
         )
       )
      BEGIN
        SELECT RAISE(ABORT, 'EVI question language must match its group');
      END
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_evi_attempt_language_insert
      BEFORE INSERT ON attempts
      WHEN NEW.exam_type = 'evi'
       AND (NEW.language_code IS NULL OR NEW.language_code NOT IN ('en', 'de', 'fr', 'es'))
      BEGIN
        SELECT RAISE(ABORT, 'EVI attempt requires a supported language_code');
      END
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_evi_attempt_language_update
      BEFORE UPDATE OF exam_type, language_code ON attempts
      WHEN NEW.exam_type = 'evi'
       AND (NEW.language_code IS NULL OR NEW.language_code NOT IN ('en', 'de', 'fr', 'es'))
      BEGIN
        SELECT RAISE(ABORT, 'EVI attempt requires a supported language_code');
      END
    ''');
  }

  Future<void> _createEfvvIntegrityTriggers(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_efvv_question_structure_insert
      BEFORE INSERT ON questions
      WHEN NEW.exam_type = 'efvv'
       AND (
         NEW.efvv_subject_id IS NULL
         OR NEW.efvv_section_id IS NULL
         OR NEW.efvv_topic_id IS NULL
         OR NOT EXISTS (
           SELECT 1
           FROM efvv_subjects subject
           INNER JOIN efvv_sections section
             ON section.id = NEW.efvv_section_id
            AND section.subject_id = subject.id
           INNER JOIN efvv_topics topic
             ON topic.id = NEW.efvv_topic_id
            AND topic.section_id = section.id
           WHERE subject.id = NEW.efvv_subject_id
             AND subject.is_enabled = 1
         )
       )
      BEGIN
        SELECT RAISE(ABORT, 'EFVV question requires a matching subject, section and topic');
      END
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_efvv_question_structure_update
      BEFORE UPDATE OF exam_type, efvv_subject_id, efvv_section_id, efvv_topic_id ON questions
      WHEN NEW.exam_type = 'efvv'
       AND (
         NEW.efvv_subject_id IS NULL
         OR NEW.efvv_section_id IS NULL
         OR NEW.efvv_topic_id IS NULL
         OR NOT EXISTS (
           SELECT 1
           FROM efvv_subjects subject
           INNER JOIN efvv_sections section
             ON section.id = NEW.efvv_section_id
            AND section.subject_id = subject.id
           INNER JOIN efvv_topics topic
             ON topic.id = NEW.efvv_topic_id
            AND topic.section_id = section.id
           WHERE subject.id = NEW.efvv_subject_id
             AND subject.is_enabled = 1
         )
       )
      BEGIN
        SELECT RAISE(ABORT, 'EFVV question requires a matching subject, section and topic');
      END
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_efvv_attempt_subject_insert
      BEFORE INSERT ON attempts
      WHEN NEW.exam_type = 'efvv'
       AND (
         NEW.efvv_subject_id IS NULL
         OR NOT EXISTS (
           SELECT 1 FROM efvv_subjects subject
           WHERE subject.id = NEW.efvv_subject_id AND subject.is_enabled = 1
         )
       )
      BEGIN
        SELECT RAISE(ABORT, 'EFVV attempt requires an enabled subject');
      END
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_efvv_attempt_subject_update
      BEFORE UPDATE OF exam_type, efvv_subject_id ON attempts
      WHEN NEW.exam_type = 'efvv'
       AND (
         NEW.efvv_subject_id IS NULL
         OR NOT EXISTS (
           SELECT 1 FROM efvv_subjects subject
           WHERE subject.id = NEW.efvv_subject_id AND subject.is_enabled = 1
         )
       )
      BEGIN
        SELECT RAISE(ABORT, 'EFVV attempt requires an enabled subject');
      END
    ''');
  }

  Future<void> _createIndexes(DatabaseExecutor db) async {
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_groups_exam_task ON question_groups(exam_type, task_kind)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_questions_exam_type ON questions(exam_type, type)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_questions_exam_type_only ON questions(exam_type)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_answer_options_question ON answer_options(question_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_questions_group_position ON questions(group_id, position_in_group)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_group_blocks_group ON group_content_blocks(group_id, position_index)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_question_blocks_question ON question_content_blocks(question_id, position_index)',
    );
    final tableNames = (await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    )).map((row) => '${row['name']}').toSet();
    if (tableNames.contains('answer_option_content_blocks')) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_answer_option_blocks_answer ON answer_option_content_blocks(answer_option_id, position_index)',
      );
    }
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_attempt_questions_attempt ON attempt_questions(attempt_id, position_index)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_attempt_questions_question ON attempt_questions(question_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_attempt_answers_attempt_question ON attempt_answers(attempt_id, question_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_attempt_answers_question ON attempt_answers(question_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_attempt_answer_options_order ON attempt_answer_options(attempt_id, question_id, position_index)',
    );

    final groupColumns = (await db.rawQuery('PRAGMA table_info(question_groups)'))
        .map((row) => '${row['name']}')
        .toSet();
    final questionColumns = (await db.rawQuery('PRAGMA table_info(questions)'))
        .map((row) => '${row['name']}')
        .toSet();
    final attemptColumns = (await db.rawQuery('PRAGMA table_info(attempts)'))
        .map((row) => '${row['name']}')
        .toSet();
    if (groupColumns.contains('language_code')) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_groups_exam_language_task ON question_groups(exam_type, language_code, task_kind)',
      );
    }
    if (questionColumns.contains('language_code')) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_questions_exam_language_type ON questions(exam_type, language_code, type)',
      );
    }
    if (attemptColumns.contains('language_code')) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_attempts_exam_language ON attempts(exam_type, language_code, started_at)',
      );
    }
    if (questionColumns.contains('efvv_subject_id')) {
      await db.execute('CREATE INDEX IF NOT EXISTS idx_questions_efvv_subject ON questions(efvv_subject_id)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_questions_efvv_section ON questions(efvv_section_id)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_questions_efvv_topic ON questions(efvv_topic_id)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_questions_exam_active ON questions(exam_type, is_active)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_questions_is_active ON questions(is_active)');
    }
    if (attemptColumns.contains('efvv_subject_id')) {
      await db.execute('CREATE INDEX IF NOT EXISTS idx_attempts_efvv_subject ON attempts(efvv_subject_id, started_at)');
    }
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _addColumnIfMissing(
        db,
        table: 'questions',
        column: 'visuals_json',
        sql: "ALTER TABLE questions ADD COLUMN visuals_json TEXT NOT NULL DEFAULT '[]'",
      );
    }
    if (oldVersion < 3) {
      await _addColumnIfMissing(
        db,
        table: 'question_groups',
        column: 'task_kind',
        sql: "ALTER TABLE question_groups ADD COLUMN task_kind TEXT NOT NULL DEFAULT ''",
      );
    }
    if (oldVersion < 5) {
      await _createAttemptAnswerOrderTable(db);
    }
    if (oldVersion < 4) {
      await _upgradeToVersion4(db);
    }
    if (oldVersion < 5) {
      await _createIndexes(db);
    }
    if (oldVersion < 6) {
      await _createMetadataTable(db);
    }
    if (oldVersion < 7) {
      await _addColumnIfMissing(
        db,
        table: 'attempts',
        column: 'attempt_mode',
        sql: "ALTER TABLE attempts ADD COLUMN attempt_mode TEXT NOT NULL DEFAULT 'official'",
      );
    }
    if (oldVersion < 8) {
      await _upgradeToVersion8(db);
    }
    if (oldVersion < 9) {
      await _upgradeToVersion9(db);
    }
    if (oldVersion < 10) {
      await _upgradeToVersion10(db);
    }
    await _seedEfvvCatalog(db);
    await _migrateLegacyEfvvIt(db);
    await _writeMetadata(db);
  }

  Future<void> _upgradeToVersion4(Database db) async {
    await _addColumnIfMissing(
      db,
      table: 'question_groups',
      column: 'component',
      sql: "ALTER TABLE question_groups ADD COLUMN component TEXT NOT NULL DEFAULT ''",
    );
    await _addColumnIfMissing(
      db,
      table: 'question_groups',
      column: 'presentation_mode',
      sql: "ALTER TABLE question_groups ADD COLUMN presentation_mode TEXT NOT NULL DEFAULT 'single_question'",
    );
    await _addColumnIfMissing(
      db,
      table: 'question_groups',
      column: 'instructions',
      sql: "ALTER TABLE question_groups ADD COLUMN instructions TEXT NOT NULL DEFAULT ''",
    );
    await _addColumnIfMissing(
      db,
      table: 'question_groups',
      column: 'source_note',
      sql: "ALTER TABLE question_groups ADD COLUMN source_note TEXT NOT NULL DEFAULT ''",
    );
    await _addColumnIfMissing(
      db,
      table: 'questions',
      column: 'position_in_group',
      sql: 'ALTER TABLE questions ADD COLUMN position_in_group INTEGER NOT NULL DEFAULT 0',
    );

    await _createRichContentTables(db);
    await _createRichContentTriggers(db);
    await _createIndexes(db);

    final groups = await db.query(
      'question_groups',
      columns: ['id', 'exam_type', 'task_kind'],
    );
    for (final group in groups) {
      if (group['exam_type'] != ExamType.tznk.id) continue;
      final taskKind = '${group['task_kind'] ?? ''}';
      await db.update(
        'question_groups',
        {
          'component': TznkStructure.inferComponent(taskKind),
          'presentation_mode': TznkStructure.inferPresentationMode(taskKind),
          'instructions': TznkStructure.defaultInstruction(taskKind),
        },
        where: 'id = ?',
        whereArgs: [group['id']],
      );
    }

    final grouped = await db.rawQuery('''
      SELECT id, group_id
      FROM questions
      WHERE group_id IS NOT NULL
      ORDER BY group_id ASC, id ASC
    ''');
    var activeGroup = -1;
    var position = 0;
    for (final row in grouped) {
      final groupId = row['group_id'] as int;
      if (groupId != activeGroup) {
        activeGroup = groupId;
        position = 0;
      }
      await db.update(
        'questions',
        {'position_in_group': position++},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }

    final legacyRows = await db.rawQuery('''
      SELECT q.id, q.group_id, q.visuals_json, g.task_kind
      FROM questions q
      LEFT JOIN question_groups g ON g.id = q.group_id
      WHERE q.exam_type = ?
        AND q.visuals_json IS NOT NULL
        AND q.visuals_json <> ''
        AND q.visuals_json <> '[]'
      ORDER BY q.group_id ASC, q.position_in_group ASC, q.id ASC
    ''', [ExamType.tznk.id]);
    final groupVisualKeys = <int, Set<String>>{};
    final groupVisualPositions = <int, int>{};
    for (final row in legacyRows) {
      final questionId = row['id'] as int;
      final groupId = row['group_id'] as int?;
      final taskKind = '${row['task_kind'] ?? ''}';
      final visuals = QuestionVisual.listFromJson(row['visuals_json'] as String?);
      final shouldShareAtGroupLevel =
          groupId != null && taskKind == TznkStructure.situationChart;

      for (var index = 0; index < visuals.length; index++) {
        final visual = visuals[index];
        if (shouldShareAtGroupLevel) {
          final key = jsonEncode(visual.toMap(includeBytes: true));
          final keys = groupVisualKeys.putIfAbsent(groupId, () => <String>{});
          if (!keys.add(key)) continue;
          final position = groupVisualPositions[groupId] ?? 0;
          await _attachVisual(
            db,
            visual: visual,
            ownerId: groupId,
            ownerTable: 'group_content_blocks',
            ownerColumn: 'group_id',
            position: position,
          );
          groupVisualPositions[groupId] = position + 1;
        } else {
          await _attachVisual(
            db,
            visual: visual,
            ownerId: questionId,
            ownerTable: 'question_content_blocks',
            ownerColumn: 'question_id',
            position: index,
          );
        }
      }
      await db.update(
        'questions',
        {'visuals_json': '[]'},
        where: 'id = ?',
        whereArgs: [questionId],
      );
    }
  }

  Future<void> _upgradeToVersion8(Database db) async {
    await _createExamLanguagesTable(db);
    await _addColumnIfMissing(
      db,
      table: 'question_groups',
      column: 'language_code',
      sql: 'ALTER TABLE question_groups ADD COLUMN language_code TEXT',
    );
    await _addColumnIfMissing(
      db,
      table: 'questions',
      column: 'language_code',
      sql: 'ALTER TABLE questions ADD COLUMN language_code TEXT',
    );
    await _addColumnIfMissing(
      db,
      table: 'attempts',
      column: 'language_code',
      sql: 'ALTER TABLE attempts ADD COLUMN language_code TEXT',
    );

    await db.update(
      'question_groups',
      {'language_code': EviLanguage.english.code},
      where: "exam_type = ? AND (language_code IS NULL OR TRIM(language_code) = '')",
      whereArgs: [ExamType.evi.id],
    );
    await db.update(
      'questions',
      {'language_code': EviLanguage.english.code},
      where: "exam_type = ? AND (language_code IS NULL OR TRIM(language_code) = '')",
      whereArgs: [ExamType.evi.id],
    );
    await db.update(
      'attempts',
      {'language_code': EviLanguage.english.code},
      where: "exam_type = ? AND (language_code IS NULL OR TRIM(language_code) = '')",
      whereArgs: [ExamType.evi.id],
    );

    await _normalizeLegacyEviGroups(db);

    const legacyKinds = <String, String>{
      'task1_matching': EviStructure.readingMatching,
      'task2_reading': EviStructure.readingSingle,
      'task3_use_of_english': EviStructure.languageUseLexis,
      'task4_use_of_english': EviStructure.languageUseGrammar,
    };
    for (final entry in legacyKinds.entries) {
      await db.update(
        'question_groups',
        {'task_kind': entry.value},
        where: 'exam_type = ? AND task_kind = ?',
        whereArgs: [ExamType.evi.id, entry.key],
      );
    }

    final untypedGroups = await db.rawQuery('''
      SELECT g.id, g.type, COUNT(q.id) AS question_count
      FROM question_groups g
      LEFT JOIN questions q ON q.group_id = g.id
      WHERE g.exam_type = 'evi'
        AND (g.task_kind IS NULL OR TRIM(g.task_kind) = '')
      GROUP BY g.id
      ORDER BY g.id ASC
    ''');
    var nextGapKind = EviStructure.languageUseLexis;
    for (final row in untypedGroups) {
      final type = QuestionType.fromId('${row['type']}');
      final count = (row['question_count'] as num?)?.toInt() ?? 0;
      String taskKind;
      if (type == QuestionType.matching && count >= 6) {
        taskKind = EviStructure.readingMatching;
      } else if (type == QuestionType.single && count >= 5) {
        taskKind = EviStructure.readingSingle;
      } else if (type == QuestionType.gap) {
        taskKind = count == 9
            ? EviStructure.languageUseGrammar
            : count == 10
                ? EviStructure.languageUseLexis
                : nextGapKind;
        nextGapKind = taskKind == EviStructure.languageUseLexis
            ? EviStructure.languageUseGrammar
            : EviStructure.languageUseLexis;
      } else {
        continue;
      }
      await db.update(
        'question_groups',
        {'task_kind': taskKind},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }

    await db.rawUpdate('''
      UPDATE questions
      SET language_code = (
        SELECT g.language_code FROM question_groups g WHERE g.id = questions.group_id
      )
      WHERE exam_type = 'evi' AND group_id IS NOT NULL
    ''');

    final eviGroups = await db.query(
      'question_groups',
      columns: ['id', 'task_kind'],
      where: 'exam_type = ?',
      whereArgs: [ExamType.evi.id],
    );
    for (final group in eviGroups) {
      final taskKind = EviStructure.normalizeTaskKind(group['task_kind']);
      await db.update(
        'question_groups',
        {
          'task_kind': taskKind,
          'component': EviStructure.inferComponent(taskKind),
          'presentation_mode': EviStructure.presentationModeForTaskKind(taskKind),
          'instructions': EviStructure.defaultInstruction(taskKind),
        },
        where: 'id = ?',
        whereArgs: [group['id']],
      );
    }

    await _migrateAllLegacyVisuals(db);
    await _createEviLanguageTriggers(db);
    await _createEfvvIntegrityTriggers(db);
    await _createIndexes(db);
  }

  Future<void> _upgradeToVersion9(Database db) async {
    final groups = await db.query(
      'question_groups',
      columns: ['id', 'task_kind'],
      where: 'exam_type = ?',
      whereArgs: [ExamType.evi.id],
    );
    for (final group in groups) {
      final taskKind = EviStructure.normalizeTaskKind(group['task_kind']);
      await db.update(
        'question_groups',
        {
          'task_kind': taskKind,
          'component': EviStructure.inferComponent(taskKind),
          'presentation_mode': EviStructure.presentationModeForTaskKind(taskKind),
          'instructions': EviStructure.defaultInstruction(taskKind),
        },
        where: 'id = ?',
        whereArgs: [group['id']],
      );
    }
    await _createIndexes(db);
  }

  Future<void> _normalizeLegacyEviGroups(Database db) async {
    final rows = await db.query(
      'questions',
      columns: ['id', 'type'],
      where: "exam_type = 'evi' AND group_id IS NULL",
      orderBy: 'type ASC, id ASC',
    );
    final byType = <QuestionType, List<int>>{};
    for (final row in rows) {
      final type = QuestionType.fromId('${row['type']}');
      byType.putIfAbsent(type, () => <int>[]).add(row['id'] as int);
    }

    Future<void> createChunks(
      QuestionType type,
      List<int> ids,
      List<({String kind, int size})> pattern,
    ) async {
      var cursor = 0;
      var patternIndex = 0;
      while (cursor < ids.length) {
        final specification = pattern[patternIndex % pattern.length];
        final remaining = ids.length - cursor;
        final size = remaining < specification.size ? remaining : specification.size;
        final taskKind = specification.kind;
        final groupId = await db.insert('question_groups', {
          'exam_type': ExamType.evi.id,
          'language_code': EviLanguage.english.code,
          'type': type.id,
          'task_kind': taskKind,
          'component': EviStructure.inferComponent(taskKind),
          'presentation_mode': EviStructure.presentationModeForTaskKind(taskKind),
          'instructions': EviStructure.defaultInstruction(taskKind),
          'source_note': 'Автоматична міграція старого банку ЄВІ до SQLite v8',
          'title': 'Мігрований комплект ЄВІ',
          'passage': '',
          'created_at': DateTime.now().toIso8601String(),
        });
        for (var offset = 0; offset < size; offset++) {
          await db.update(
            'questions',
            {
              'group_id': groupId,
              'position_in_group': offset,
              'language_code': EviLanguage.english.code,
            },
            where: 'id = ?',
            whereArgs: [ids[cursor + offset]],
          );
        }
        cursor += size;
        patternIndex++;
      }
    }

    await createChunks(
      QuestionType.matching,
      byType[QuestionType.matching] ?? const <int>[],
      const [(kind: EviStructure.readingMatching, size: 6)],
    );
    await createChunks(
      QuestionType.single,
      byType[QuestionType.single] ?? const <int>[],
      const [(kind: EviStructure.readingSingle, size: 5)],
    );
    await createChunks(
      QuestionType.gap,
      byType[QuestionType.gap] ?? const <int>[],
      const [
        (kind: EviStructure.languageUseLexis, size: 10),
        (kind: EviStructure.languageUseGrammar, size: 9),
      ],
    );
  }

  Future<void> _migrateAllLegacyVisuals(Database db) async {
    final legacyRows = await db.rawQuery('''
      SELECT q.id, q.group_id, q.visuals_json, q.exam_type, g.task_kind
      FROM questions q
      LEFT JOIN question_groups g ON g.id = q.group_id
      WHERE q.visuals_json IS NOT NULL
        AND q.visuals_json <> ''
        AND q.visuals_json <> '[]'
      ORDER BY q.group_id ASC, q.position_in_group ASC, q.id ASC
    ''');
    for (final row in legacyRows) {
      final questionId = row['id'] as int;
      final existing = Sqflite.firstIntValue(await db.rawQuery(
        'SELECT COUNT(*) FROM question_content_blocks WHERE question_id = ?',
        [questionId],
      )) ?? 0;
      if (existing == 0) {
        final visuals = QuestionVisual.listFromJson(row['visuals_json'] as String?);
        for (var index = 0; index < visuals.length; index++) {
          await _attachVisual(
            db,
            visual: visuals[index],
            ownerId: questionId,
            ownerTable: 'question_content_blocks',
            ownerColumn: 'question_id',
            position: index,
          );
        }
      }
      await db.update(
        'questions',
        {'visuals_json': '[]'},
        where: 'id = ?',
        whereArgs: [questionId],
      );
    }
  }

  Future<void> _addColumnIfMissing(
    DatabaseExecutor db, {
    required String table,
    required String column,
    required String sql,
  }) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    if (!columns.any((item) => item['name'] == column)) {
      await db.execute(sql);
    }
  }

  Future<void> _seedIfEmpty() async {
    final db = await database;
    final count = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM questions'),
    );
    if ((count ?? 0) > 0) return;

    await db.transaction((txn) async {
      await _seedEvi(txn);
      await _seedTznk(txn);
      await _seedEfvv(txn);
    });
  }

  Future<void> _seedEvi(Transaction txn) async {
    const assetPath = 'assets/examples/evi_multilingual_demo_v23.json';
    final Map<String, Object?> decoded;
    try {
      final data = await rootBundle.load(assetPath);
      if (data.lengthInBytes == 0) return;
      final raw = utf8.decode(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      final value = jsonDecode(raw);
      if (value is! Map) return;
      decoded = Map<String, Object?>.from(value);
    } catch (_) {
      return;
    }

    final groups = (decoded['groups'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, Object?>.from(item))
        .toList(growable: false);
    for (final group in groups) {
      final languageCode = EviLanguage.normalizeCode(
        group['languageCode'] ?? group['language_code'] ?? group['language'],
      );
      if (languageCode == null) continue;
      final type = QuestionType.fromId('${group['type'] ?? 'single'}');
      final groupId = await _insertGroupTxn(
        txn,
        examType: ExamType.evi,
        languageCode: languageCode,
        type: type,
        taskKind: '${group['taskKind'] ?? group['task_kind'] ?? ''}',
        component: '${group['component'] ?? ''}',
        presentationMode: '${group['presentationMode'] ?? group['presentation_mode'] ?? EviStructure.presentationModeForTaskKind(group['taskKind'] ?? group['task_kind'])}',
        instructions: '${group['instructions'] ?? ''}',
        sourceNote: '${group['sourceNote'] ?? group['source_note'] ?? ''}',
        title: '${group['title'] ?? 'ЄВІ'}',
        passage: '${group['passage'] ?? ''}',
        visuals: (group['visuals'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, Object?>.from(item))
            .toList(),
      );
      final questions = (group['questions'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, Object?>.from(item))
          .toList();
      for (var index = 0; index < questions.length; index++) {
        final question = questions[index];
        final answers = (question['answers'] as List? ?? const [])
            .whereType<Map>()
            .map((rawAnswer) {
              final answer = Map<String, Object?>.from(rawAnswer);
              return <String, Object?>{
                'label': '${answer['label'] ?? ''}',
                'text': '${answer['text'] ?? ''}',
                'is_correct': answer['isCorrect'] == true || answer['is_correct'] == 1 ? 1 : 0,
              };
            }).toList();
        await _insertQuestionTxn(
          txn,
          examType: ExamType.evi,
          languageCode: languageCode,
          type: QuestionType.fromId('${question['type'] ?? type.id}'),
          groupId: groupId,
          positionInGroup: (question['positionInGroup'] as num?)?.toInt() ?? index,
          text: '${question['text'] ?? ''}',
          explanation: '${question['explanation'] ?? ''}',
          answers: answers,
          visuals: (question['visuals'] as List? ?? const [])
              .whereType<Map>()
              .map((item) => Map<String, Object?>.from(item))
              .toList(),
        );
      }
    }
  }

  Future<void> _seedTznk(Transaction txn) async {
    const assetPath = 'assets/examples/tznk_demo_official_v17.json';

    final Map<String, Object?> decoded;
    try {
      final data = await rootBundle.load(assetPath);
      if (data.lengthInBytes == 0) {
        return;
      }
      final raw = utf8.decode(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      final value = jsonDecode(raw);
      if (value is! Map) {
        return;
      }
      decoded = Map<String, Object?>.from(value);
    } catch (_) {
      return;
    }

    final groups = (decoded['groups'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, Object?>.from(item))
        .toList(growable: false);

    for (final group in groups) {
      final type = QuestionType.fromId('${group['type'] ?? 'single'}');
      final groupId = await _insertGroupTxn(
        txn,
        examType: ExamType.tznk,
        type: type,
        taskKind: '${group['taskKind'] ?? group['task_kind'] ?? ''}',
        component: '${group['component'] ?? ''}',
        presentationMode:
            '${group['presentationMode'] ?? group['presentation_mode'] ?? TznkStructure.presentationSingleQuestion}',
        instructions: '${group['instructions'] ?? ''}',
        sourceNote: '${group['sourceNote'] ?? group['source_note'] ?? ''}',
        title: '${group['title'] ?? 'ТЗНК'}',
        passage: '${group['passage'] ?? ''}',
        visuals: (group['visuals'] as List? ?? const [])
            .cast<Map<String, Object?>>(),
      );

      final questions = (group['questions'] as List? ?? const [])
          .cast<Map<String, Object?>>();
      for (var index = 0; index < questions.length; index++) {
        final question = questions[index];
        final answers = (question['answers'] as List? ?? const [])
            .cast<Map<String, Object?>>()
            .map(
              (answer) => {
                'label': '${answer['label'] ?? ''}',
                'text': '${answer['text'] ?? ''}',
                'is_correct': answer['isCorrect'] == true ||
                        answer['is_correct'] == 1
                    ? 1
                    : 0,
              },
            )
            .toList();
        final skill = '${question['skill'] ?? ''}'.trim();
        final explanation = '${question['explanation'] ?? ''}'.trim();

        await _insertQuestionTxn(
          txn,
          examType: ExamType.tznk,
          type: type,
          groupId: groupId,
          positionInGroup: (question['positionInGroup'] as int?) ?? index,
          text: '${question['text'] ?? ''}',
          explanation: skill.isEmpty ? explanation : '[$skill] $explanation',
          answers: answers,
          visuals: (question['visuals'] as List? ?? const [])
              .cast<Map<String, Object?>>(),
        );
      }
    }
  }

  Future<void> _seedEfvv(Transaction txn) async {
    const assetPath = 'assets/examples/efvv_10_subjects_demo_v24.json';
    final Map<String, Object?> decoded;
    try {
      final data = await rootBundle.load(assetPath);
      if (data.lengthInBytes == 0) return;
      final raw = utf8.decode(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      final value = jsonDecode(raw);
      if (value is! Map) return;
      decoded = Map<String, Object?>.from(value);
    } catch (_) {
      return;
    }

    final subjectRows = await txn.query('efvv_subjects', columns: ['id', 'code']);
    final subjectIds = <String, int>{
      for (final row in subjectRows) '${row['code']}': row['id'] as int,
    };
    final sectionRows = await txn.rawQuery('''
      SELECT s.id, s.code, subj.code AS subject_code
      FROM efvv_sections s
      JOIN efvv_subjects subj ON subj.id = s.subject_id
    ''');
    final sectionIds = <String, int>{
      for (final row in sectionRows)
        '${row['subject_code']}:${row['code']}': row['id'] as int,
    };
    final topicRows = await txn.rawQuery('''
      SELECT t.id, t.code, subj.code AS subject_code, s.code AS section_code
      FROM efvv_topics t
      JOIN efvv_sections s ON s.id = t.section_id
      JOIN efvv_subjects subj ON subj.id = s.subject_id
    ''');
    final topicIds = <String, int>{
      for (final row in topicRows)
        '${row['subject_code']}:${row['section_code']}:${row['code']}': row['id'] as int,
    };

    final questions = (decoded['questions'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, Object?>.from(item));
    for (final question in questions) {
      final subjectCode = '${question['subjectCode'] ?? ''}'.trim();
      final sectionCode = '${question['sectionCode'] ?? ''}'.trim();
      final topicCode = '${question['topicCode'] ?? ''}'.trim();
      final subjectId = subjectIds[subjectCode];
      final sectionId = sectionIds['$subjectCode:$sectionCode'];
      final topicId = topicIds['$subjectCode:$sectionCode:$topicCode'];
      if (subjectId == null || sectionId == null || topicId == null) continue;

      final answers = (question['answers'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, Object?>.from(item))
          .toList(growable: false);
      if (answers.length != 4 ||
          answers.where((answer) => answer['isCorrect'] == true).length != 1) {
        continue;
      }
      final stableKey = '${question['stableKey'] ?? ''}'.trim();
      final text = '${question['text'] ?? ''}'.trim();
      if (stableKey.isEmpty || text.isEmpty) continue;
      final normalizedAnswers = answers
          .map(
            (answer) => <String, Object?>{
              'label': '${answer['label'] ?? ''}'.trim(),
              'text': '${answer['text'] ?? ''}',
              'is_correct': answer['isCorrect'] == true ? 1 : 0,
            },
          )
          .toList(growable: false);
      final hash = _makeQuestionHash(
        examType: ExamType.efvv,
        type: QuestionType.single,
        text: text,
        answers: normalizedAnswers,
      );
      final questionId = await txn.insert(
        'questions',
        {
          'exam_type': ExamType.efvv.id,
          'language_code': null,
          'type': QuestionType.single.id,
          'group_id': null,
          'position_in_group': 0,
          'text': text,
          'explanation': '${question['explanation'] ?? ''}',
          'visuals_json': '[]',
          'hash': hash,
          'stable_key': stableKey,
          'efvv_subject_id': subjectId,
          'efvv_section_id': sectionId,
          'efvv_topic_id': topicId,
          'cognitive_level': '${question['cognitiveLevel'] ?? ''}',
          'difficulty': '${question['difficulty'] ?? ''}',
          'program_version': '${question['programVersion'] ?? ''}',
          'source_reference': 'Синтетичний демонстраційний банк Mentorix v24',
          'is_active': 1,
          'created_at': DateTime.now().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      if (questionId == 0) continue;
      for (final answer in normalizedAnswers) {
        await txn.insert('answer_options', {
          'question_id': questionId,
          'label': answer['label'],
          'text': answer['text'],
          'is_correct': answer['is_correct'],
        });
      }
    }
  }

  Future<int> _insertGroupTxn(
    Transaction txn, {
    required ExamType examType,
    required QuestionType type,
    String? languageCode,
    required String title,
    required String passage,
    String taskKind = '',
    String component = '',
    String presentationMode = '',
    String instructions = '',
    String sourceNote = '',
    List<Map<String, Object?>> visuals = const [],
  }) async {
    final normalizedLanguage = examType == ExamType.evi
        ? EviLanguage.normalizeCode(languageCode)
        : null;
    if (examType == ExamType.evi && normalizedLanguage == null) {
      throw const FormatException('Група ЄВІ повинна містити languageCode.');
    }
    final normalizedTaskKind = examType == ExamType.evi
        ? EviStructure.normalizeTaskKind(taskKind)
        : taskKind;
    final normalizedComponent = examType == ExamType.evi && component.trim().isEmpty
        ? EviStructure.inferComponent(normalizedTaskKind)
        : component;
    final normalizedPresentation = examType == ExamType.evi
        ? (presentationMode.trim().isEmpty
            ? EviStructure.presentationModeForTaskKind(normalizedTaskKind)
            : presentationMode.trim())
        : (presentationMode.trim().isEmpty
            ? TznkStructure.presentationSingleQuestion
            : presentationMode.trim());
    final normalizedInstructions = examType == ExamType.evi && instructions.trim().isEmpty
        ? EviStructure.defaultInstruction(normalizedTaskKind)
        : instructions;

    final groupId = await txn.insert('question_groups', {
      'exam_type': examType.id,
      'language_code': normalizedLanguage,
      'type': type.id,
      'task_kind': normalizedTaskKind,
      'component': normalizedComponent,
      'presentation_mode': normalizedPresentation,
      'instructions': normalizedInstructions,
      'source_note': sourceNote,
      'title': title,
      'passage': passage,
      'created_at': DateTime.now().toIso8601String(),
    });

    if (visuals.isNotEmpty) {
      for (var index = 0; index < visuals.length; index++) {
        await _attachVisual(
          txn,
          visual: QuestionVisual.fromMap(visuals[index]),
          ownerId: groupId,
          ownerTable: 'group_content_blocks',
          ownerColumn: 'group_id',
          position: index,
        );
      }
    }
    return groupId;
  }

  Future<int?> _insertQuestionTxn(
    Transaction txn, {
    required ExamType examType,
    required QuestionType type,
    String? languageCode,
    int? groupId,
    int positionInGroup = 0,
    required String text,
    required String explanation,
    required List<Map<String, Object?>> answers,
    List<Map<String, Object?>> visuals = const [],
  }) async {
    final normalizedLanguage = examType == ExamType.evi
        ? EviLanguage.normalizeCode(languageCode)
        : null;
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

    final questionId = await txn.insert(
      'questions',
      {
        'exam_type': examType.id,
        'language_code': normalizedLanguage,
        'type': type.id,
        'group_id': groupId,
        'position_in_group': positionInGroup,
        'text': text,
        'explanation': explanation,
        'visuals_json': '[]',
        'hash': hash,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    if (questionId == 0) return null;

    for (final answer in answers) {
      await txn.insert('answer_options', {
        'question_id': questionId,
        'label': answer['label'],
        'text': answer['text'],
        'is_correct': answer['is_correct'],
      });
    }

    if (visuals.isNotEmpty) {
      for (var index = 0; index < visuals.length; index++) {
        await _attachVisual(
          txn,
          visual: QuestionVisual.fromMap(visuals[index]),
          ownerId: questionId,
          ownerTable: 'question_content_blocks',
          ownerColumn: 'question_id',
          position: index,
        );
      }
    }

    return questionId;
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
    final columnCount = [
      visual.headers.length,
      ...visual.rows.map((row) => row.length),
    ].fold<int>(0, (max, value) => value > max ? value : max);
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
    switch (type.trim().toLowerCase()) {
      case 'image':
      case 'table':
      case 'formula':
      case 'scheme':
      case 'caption':
      case 'text':
        return type.trim().toLowerCase();
      default:
        return 'text';
    }
  }

  String _guessMimeType(String source) {
    final lower = source.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.svg')) return 'image/svg+xml';
    return 'image/jpeg';
  }

  String _makeQuestionHash({
    required ExamType examType,
    required QuestionType type,
    required String text,
    required List<Map<String, Object?>> answers,
    String? languageCode,
  }) {
    final payload = jsonEncode({
      'exam': examType.id,
      'type': type.id,
      'language': EviLanguage.normalizeCode(languageCode),
      'text': text.trim().toLowerCase(),
      'answers': answers
          .map((answer) => {
                'label': answer['label'],
                'text': '${answer['text']}'.trim().toLowerCase(),
                'is_correct': answer['is_correct'],
              })
          .toList(),
    });
    return base64Url.encode(utf8.encode(payload));
  }
}

class PortableDatabaseSummary {
  const PortableDatabaseSummary({
    required this.schemaVersion,
    required this.fileBytes,
    required this.groups,
    required this.questions,
    required this.answers,
    required this.media,
    required this.embeddedMedia,
    required this.externalMedia,
    required this.tables,
    required this.tableCells,
    required this.contentBlocks,
    required this.attempts,
    required this.tznkQuestions,
    required this.eviQuestionsByLanguage,
    required this.efvvQuestionsBySubject,
    this.schemaId,
  });

  final int schemaVersion;
  final String? schemaId;
  final int fileBytes;
  final int groups;
  final int questions;
  final int answers;
  final int media;
  final int embeddedMedia;
  final int externalMedia;
  final int tables;
  final int tableCells;
  final int contentBlocks;
  final int attempts;
  final int tznkQuestions;
  final Map<String, int> eviQuestionsByLanguage;
  final Map<String, int> efvvQuestionsBySubject;

  int get eviQuestions => eviQuestionsByLanguage.values.fold(0, (a, b) => a + b);
  int get efvvQuestions => efvvQuestionsBySubject.values.fold(0, (a, b) => a + b);
  bool get isFullyPortable => externalMedia == 0;
}
