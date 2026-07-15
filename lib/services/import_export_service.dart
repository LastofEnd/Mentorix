import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'package:mentorix/utils/evi_structure.dart';
import 'package:mentorix/utils/exam_config.dart';
import 'package:mentorix/utils/question_type.dart';
import 'package:mentorix/data/app_database.dart';
import 'package:mentorix/repos/question_repository.dart';

typedef ImportProgressCallback = void Function(ImportProgress progress);

class ImportExportService {
  ImportExportService({
    QuestionRepository? questionRepository,
    AppDatabase? database,
  })  : _questionRepository = questionRepository ?? QuestionRepository(),
        _database = database ?? AppDatabase.instance;

  final QuestionRepository _questionRepository;
  final AppDatabase _database;

  Future<ImportResult> importQuestionsFromPickedFile({
    ExamType? defaultExamType,
    ImportProgressCallback? onProgress,
    bool databaseOnly = false,
  }) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: databaseOnly
          ? const ['mentorixdb']
          : const [
              'mentorixdb',
              'db',
              'sqlite',
              'sqlite3',
              'json',
              'csv',
              'txt',
              'mtx',
            ],
      withData: true,
    );
    if (result == null || result.files.isEmpty) {
      onProgress?.call(const ImportProgress(done: 0, total: 0, stage: 'Імпорт скасовано'));
      return const ImportResult(cancelled: true);
    }

    final picked = result.files.single;
    final extension = picked.extension?.toLowerCase();
    final bytes = picked.bytes ??
        (picked.path == null ? null : await File(picked.path!).readAsBytes());
    if (bytes == null) {
      throw FileSystemException('Не вдалося прочитати вибраний файл.');
    }

    final isDatabaseExtension = const {
      'mentorixdb',
      'db',
      'sqlite',
      'sqlite3',
    }.contains(extension);
    final isSqliteHeader = _hasSqliteHeader(bytes);
    if (databaseOnly && !isSqliteHeader) {
      throw const FormatException(
        'Обраний файл не є повною SQLite-базою Mentorix.',
      );
    }
    if (isDatabaseExtension || isSqliteHeader) {
      onProgress?.call(
        const ImportProgress(
          done: 0,
          total: 0,
          stage: 'Читання структури SQLite-бази',
        ),
      );
      String? temporaryPath;
      late final String sourcePath;
      final pickedPath = picked.path;
      if (pickedPath != null) {
        sourcePath = pickedPath;
      } else {
        final generatedPath = await _writeTemporaryDatabase(bytes);
        temporaryPath = generatedPath;
        sourcePath = generatedPath;
      }
      try {
        final summary = await _database.importPortableDatabase(
          sourcePath,
          onProgress: (done, total, stage) {
            onProgress?.call(
              ImportProgress(done: done, total: total, stage: stage),
            );
          },
        );
        return ImportResult(
          inserted: summary.questions,
          databaseImported: true,
          databaseSummary: summary,
        );
      } finally {
        if (temporaryPath != null) {
          final temporary = File(temporaryPath!);
          if (await temporary.exists()) await temporary.delete();
        }
      }
    }

    final content = utf8.decode(bytes);
    if (extension == 'json') {
      return _importJson(
        content,
        defaultExamType: defaultExamType,
        onProgress: onProgress,
      );
    }
    if (extension == 'txt' || extension == 'mtx') {
      return _importMentorixTemplate(
        content,
        defaultExamType: defaultExamType,
        onProgress: onProgress,
      );
    }
    return _importCsv(
      content,
      defaultExamType: defaultExamType,
      onProgress: onProgress,
    );
  }

  Future<DatabaseExportResult?> exportDatabaseFile({
    ImportProgressCallback? onProgress,
  }) async {
    final fileName =
        'mentorix_database_${DateTime.now().millisecondsSinceEpoch}.mentorixdb';
    final temporaryDirectory = await getTemporaryDirectory();
    final temporaryPath =
        '${temporaryDirectory.path}/mentorix_export_${DateTime.now().microsecondsSinceEpoch}.mentorixdb';
    final temporaryFile = File(temporaryPath);

    try {
      onProgress?.call(
        const ImportProgress(
          done: 0,
          total: 0,
          stage: 'Підготовка перевіреної копії БД',
        ),
      );
      final summary = await _database.exportPortableDatabase(temporaryPath);
      final bytes = await temporaryFile.readAsBytes();

      onProgress?.call(
        const ImportProgress(
          done: 1,
          total: 2,
          stage: 'Оберіть місце збереження',
        ),
      );
      final selectedPath = await FilePicker.platform.saveFile(
        dialogTitle: 'Зберегти повну базу Mentorix',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: const ['mentorixdb'],
        bytes: bytes,
      );
      if (selectedPath == null || selectedPath.trim().isEmpty) {
        return null;
      }

      var finalPath = selectedPath;
      final isContentUri = finalPath.startsWith('content://');
      if (!isContentUri) {
        if (!finalPath.toLowerCase().endsWith('.mentorixdb')) {
          finalPath = '$finalPath.mentorixdb';
        }
        await File(finalPath).writeAsBytes(bytes, flush: true);
        await _database.inspectPortableDatabase(
          finalPath,
          requireEmbeddedMedia: true,
        );
      }

      onProgress?.call(
        const ImportProgress(
          done: 2,
          total: 2,
          stage: 'Експорт завершено',
        ),
      );
      return DatabaseExportResult(path: finalPath, summary: summary);
    } finally {
      if (await temporaryFile.exists()) {
        await temporaryFile.delete();
      }
    }
  }

  Future<String> exportDatabaseToJson() async {
    final payload = await _questionRepository.exportAll();
    final text = const JsonEncoder.withIndent('  ').convert(payload);
    final fileName =
        'mentorix_legacy_${DateTime.now().millisecondsSinceEpoch}.json';
    final path = await _fallbackExportPath(fileName);
    await File(path).writeAsString(text, encoding: utf8);
    return path;
  }

  bool _hasSqliteHeader(List<int> bytes) {
    if (bytes.length < 16) return false;
    const header = <int>[
      0x53, 0x51, 0x4C, 0x69, 0x74, 0x65, 0x20, 0x66,
      0x6F, 0x72, 0x6D, 0x61, 0x74, 0x20, 0x33, 0x00,
    ];
    for (var index = 0; index < header.length; index++) {
      if (bytes[index] != header[index]) return false;
    }
    return true;
  }

  Future<String> _writeTemporaryDatabase(List<int> bytes) async {
    final directory = await getTemporaryDirectory();
    final path =
        '${directory.path}/mentorix_import_${DateTime.now().microsecondsSinceEpoch}.mentorixdb';
    await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }

  Future<String> _fallbackExportPath(String fileName) async {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}/$fileName';
  }

  Future<ImportResult> _importJson(
    String content, {
    ExamType? defaultExamType,
    ImportProgressCallback? onProgress,
  }) async {
    final decoded = jsonDecode(content);
    var inserted = 0;
    var skipped = 0;
    var processed = 0;
    final total = _countJsonQuestions(decoded);
    _emitProgress(onProgress, processed, total, 'Підготовка JSON');

    if (decoded is List) {
      for (final item in decoded) {
        final ok = await _insertQuestionFromJson(
          item as Map<String, Object?>,
          defaultExamType: defaultExamType,
        );
        ok ? inserted++ : skipped++;
        processed++;
        _emitProgress(onProgress, processed, total, 'Імпорт JSON');
      }
      _emitProgress(onProgress, processed, total, 'Імпорт завершено');
      return ImportResult(inserted: inserted, skipped: skipped);
    }

    if (decoded is! Map<String, Object?>) {
      throw Exception('JSON має бути обʼєктом або масивом питань.');
    }

    if (decoded['schema'] == 'mentorix.v1' || decoded['schema'] == 'mentorix.v2' || decoded['schema'] == 'mentorix.v3' || decoded['schema'] == 'mentorix.v4') {
      return _importMentorixDump(decoded, onProgress: onProgress);
    }

    if (decoded['groups'] is List) {
      final groups = decoded['groups'] as List;
      for (final groupRaw in groups) {
        final group = groupRaw as Map<String, Object?>;
        final examType = _readExamType(group['examType'], defaultExamType);
        final type = QuestionType.fromId('${group['type'] ?? 'gap'}');
        final groupLanguage = _resolveLanguageCode(examType, group);
        final groupId = await _questionRepository.insertGroup(
          examType: examType,
          languageCode: groupLanguage,
          type: type,
          taskKind: '${group['taskKind'] ?? group['task_kind'] ?? ''}',
          component: '${group['component'] ?? ''}',
          presentationMode: '${group['presentationMode'] ?? group['presentation_mode'] ?? ''}',
          instructions: '${group['instructions'] ?? ''}',
          sourceNote: '${group['sourceNote'] ?? group['source_note'] ?? ''}',
          title: '${group['title'] ?? 'Без назви'}',
          passage: '${group['passage'] ?? ''}',
          visuals: _readVisuals(group),
        );
        final questions = (group['questions'] as List?) ?? const [];
        for (final questionRaw in questions) {
          final ok = await _insertQuestionFromJson(
            questionRaw as Map<String, Object?>,
            defaultExamType: examType,
            forcedGroupId: groupId,
            forcedType: type,
            forcedLanguageCode: groupLanguage,
          );
          ok ? inserted++ : skipped++;
          processed++;
          _emitProgress(onProgress, processed, total, 'Імпорт груп JSON');
        }
      }
    }

    if (decoded['questions'] is List) {
      final questions = decoded['questions'] as List;
      for (final questionRaw in questions) {
        final ok = await _insertQuestionFromJson(
          questionRaw as Map<String, Object?>,
          defaultExamType: defaultExamType,
        );
        ok ? inserted++ : skipped++;
        processed++;
        _emitProgress(onProgress, processed, total, 'Імпорт питань JSON');
      }
    }

    if (decoded['questionGroups'] is List && decoded['questions'] is List) {
      final oldGroupToNew = <int, int>{};
      for (final groupRaw in decoded['questionGroups'] as List) {
        final group = groupRaw as Map<String, Object?>;
        final oldId = group['id'] as int?;
        if (oldId == null) continue;
        final groupExamType = ExamType.fromId('${group['exam_type']}');
        final newId = await _questionRepository.insertGroup(
          examType: groupExamType,
          languageCode: _resolveLanguageCode(groupExamType, group),
          type: QuestionType.fromId('${group['type']}'),
          taskKind: '${group['task_kind'] ?? group['taskKind'] ?? ''}',
          component: '${group['component'] ?? ''}',
          presentationMode: '${group['presentation_mode'] ?? group['presentationMode'] ?? ''}',
          instructions: '${group['instructions'] ?? ''}',
          sourceNote: '${group['source_note'] ?? group['sourceNote'] ?? ''}',
          title: '${group['title']}',
          passage: '${group['passage']}',
          visuals: _readVisuals(group),
        );
        oldGroupToNew[oldId] = newId;
      }

      final answers = (decoded['answerOptions'] as List? ?? const [])
          .cast<Map<String, Object?>>();
      final answersByQuestion = <int, List<Map<String, Object?>>>{};
      for (final answer in answers) {
        final questionId = answer['question_id'] as int?;
        if (questionId == null) continue;
        answersByQuestion.putIfAbsent(questionId, () => []).add(answer);
      }

      for (final questionRaw in decoded['questions'] as List) {
        final question = questionRaw as Map<String, Object?>;
        final oldQuestionId = question['id'] as int?;
        if (oldQuestionId == null) continue;
        final importedAnswers = (answersByQuestion[oldQuestionId] ?? const [])
            .map(
              (answer) => ImportedAnswer(
                label: '${answer['label']}',
                text: '${answer['text']}',
                isCorrect: answer['is_correct'] == 1,
              ),
            )
            .toList();
        if (importedAnswers.isEmpty) continue;
        final groupId = question['group_id'] == null
            ? null
            : oldGroupToNew[question['group_id'] as int];
        final questionExamType = ExamType.fromId('${question['exam_type']}');
        final ok = await _questionRepository.insertQuestion(
          examType: questionExamType,
          languageCode: _resolveLanguageCode(questionExamType, question),
          type: QuestionType.fromId('${question['type']}'),
          groupId: groupId,
          positionInGroup: _readInt(question['position_in_group'] ?? question['positionInGroup']),
          text: '${question['text']}',
          explanation: '${question['explanation'] ?? ''}',
          answers: importedAnswers,
          visuals: _readVisuals(question),
        );
        ok ? inserted++ : skipped++;
        processed++;
        _emitProgress(onProgress, processed, total, 'Імпорт дампу JSON');
      }
    }

    _emitProgress(onProgress, processed, total, 'Імпорт завершено');
    return ImportResult(inserted: inserted, skipped: skipped);
  }

  Future<ImportResult> _importMentorixDump(
    Map<String, Object?> decoded, {
    ImportProgressCallback? onProgress,
  }) async {
    var inserted = 0;
    var skipped = 0;
    var processed = 0;
    final total = _countJsonQuestions(decoded);
    _emitProgress(onProgress, processed, total, 'Підготовка дампу Mentorix');
    final oldGroupToNew = <int, int>{};

    for (final groupRaw in decoded['questionGroups'] as List? ?? const []) {
      final group = groupRaw as Map<String, Object?>;
      final oldId = group['id'] as int?;
      if (oldId == null) continue;
      final groupExamType = ExamType.fromId('${group['exam_type']}');
      final newId = await _questionRepository.insertGroup(
        examType: groupExamType,
        languageCode: _resolveLanguageCode(groupExamType, group),
        type: QuestionType.fromId('${group['type']}'),
        taskKind: '${group['task_kind'] ?? group['taskKind'] ?? ''}',
        component: '${group['component'] ?? ''}',
        presentationMode: '${group['presentation_mode'] ?? group['presentationMode'] ?? ''}',
        instructions: '${group['instructions'] ?? ''}',
        sourceNote: '${group['source_note'] ?? group['sourceNote'] ?? ''}',
        title: '${group['title']}',
        passage: '${group['passage']}',
        visuals: _readVisuals(group),
      );
      oldGroupToNew[oldId] = newId;
    }

    final answers = (decoded['answerOptions'] as List? ?? const [])
        .cast<Map<String, Object?>>();
    final answersByQuestion = <int, List<Map<String, Object?>>>{};
    for (final answer in answers) {
      final questionId = answer['question_id'] as int?;
      if (questionId == null) continue;
      answersByQuestion.putIfAbsent(questionId, () => []).add(answer);
    }

    for (final questionRaw in decoded['questions'] as List? ?? const []) {
      final question = questionRaw as Map<String, Object?>;
      final oldQuestionId = question['id'] as int?;
      if (oldQuestionId == null) continue;
      final importedAnswers = (answersByQuestion[oldQuestionId] ?? const [])
          .map(
            (answer) => ImportedAnswer(
              label: '${answer['label']}',
              text: '${answer['text']}',
              isCorrect: answer['is_correct'] == 1,
            ),
          )
          .toList();
      if (importedAnswers.isEmpty) {
        skipped++;
        continue;
      }
      final groupId = question['group_id'] == null
          ? null
          : oldGroupToNew[question['group_id'] as int];
      final questionExamType = ExamType.fromId('${question['exam_type']}');
      final ok = await _questionRepository.insertQuestion(
        examType: questionExamType,
        languageCode: _resolveLanguageCode(questionExamType, question),
        type: QuestionType.fromId('${question['type']}'),
        groupId: groupId,
        positionInGroup: _readInt(question['position_in_group'] ?? question['positionInGroup']),
        text: '${question['text']}',
        explanation: '${question['explanation'] ?? ''}',
        answers: importedAnswers,
        visuals: _readVisuals(question),
      );
      ok ? inserted++ : skipped++;
      processed++;
      _emitProgress(onProgress, processed, total, 'Імпорт дампу Mentorix');
    }

    _emitProgress(onProgress, processed, total, 'Імпорт завершено');
    return ImportResult(inserted: inserted, skipped: skipped);
  }

  Future<bool> _insertQuestionFromJson(
    Map<String, Object?> item, {
    ExamType? defaultExamType,
    int? forcedGroupId,
    QuestionType? forcedType,
    String? forcedLanguageCode,
  }) async {
    final examType = _readExamType(item['examType'] ?? item['exam_type'], defaultExamType);
    final type = forcedType ?? QuestionType.fromId('${item['type'] ?? 'single'}');
    final languageCode = forcedLanguageCode ?? _resolveLanguageCode(examType, item);
    final answersRaw = (item['answers'] as List?) ?? const [];
    final answers = answersRaw.map((raw) {
      final answer = raw as Map<String, Object?>;
      return ImportedAnswer(
        label: '${answer['label'] ?? ''}',
        text: '${answer['text'] ?? ''}',
        isCorrect: answer['isCorrect'] == true || answer['is_correct'] == 1,
      );
    }).toList();

    int? groupId = forcedGroupId;
    if (groupId == null && (item['groupTitle'] != null || item['groupPassage'] != null)) {
      groupId = await _questionRepository.insertGroup(
        examType: examType,
        languageCode: languageCode,
        type: type,
        taskKind: '${item['taskKind'] ?? item['task_kind'] ?? ''}',
        component: '${item['groupComponent'] ?? item['component'] ?? ''}',
        presentationMode: '${item['groupPresentationMode'] ?? item['presentationMode'] ?? item['presentation_mode'] ?? ''}',
        instructions: '${item['groupInstructions'] ?? item['instructions'] ?? ''}',
        sourceNote: '${item['groupSourceNote'] ?? item['sourceNote'] ?? item['source_note'] ?? ''}',
        title: '${item['groupTitle'] ?? type.title}',
        passage: '${item['groupPassage'] ?? ''}',
        visuals: _readVisualCollection(item['groupVisuals']),
      );
    }

    return _questionRepository.insertQuestion(
      examType: examType,
      languageCode: languageCode,
      type: type,
      groupId: groupId,
      positionInGroup: _readInt(item['positionInGroup'] ?? item['position_in_group']),
      text: '${item['text'] ?? item['question'] ?? item['left'] ?? ''}',
      explanation: '${item['explanation'] ?? ''}',
      answers: answers,
      visuals: _readVisuals(item),
    );
  }

  Future<ImportResult> _importMentorixTemplate(
    String content, {
    ExamType? defaultExamType,
    ImportProgressCallback? onProgress,
  }) async {
    final blocks = _splitTemplateBlocks(content);
    var inserted = 0;
    var skipped = 0;
    var processed = 0;
    final total = blocks.length;
    _emitProgress(onProgress, processed, total, 'Підготовка TXT/MTX');

    for (final block in blocks) {
      try {
        final parsedQuestions = _parseTemplateBlock(block, defaultExamType: defaultExamType);
        if (parsedQuestions.isEmpty) {
          skipped++;
          continue;
        }

        int? groupId;
        final first = parsedQuestions.first;
        if ((first.groupTitle ?? '').trim().isNotEmpty ||
            (first.groupPassage ?? '').trim().isNotEmpty ||
            parsedQuestions.length > 1) {
          groupId = await _questionRepository.insertGroup(
            examType: first.examType,
            languageCode: first.languageCode,
            type: first.type,
            taskKind: (first.groupTaskKind ?? '').trim(),
            component: (first.groupComponent ?? '').trim(),
            presentationMode: (first.groupPresentationMode ?? '').trim(),
            instructions: (first.groupInstructions ?? '').trim(),
            sourceNote: (first.groupSourceNote ?? '').trim(),
            title: (first.groupTitle ?? first.type.title).trim(),
            passage: (first.groupPassage ?? '').trim(),
            visuals: first.visuals,
          );
        }

        for (final parsed in parsedQuestions) {
          final ok = await _questionRepository.insertQuestion(
            examType: parsed.examType,
            languageCode: parsed.languageCode,
            type: parsed.type,
            groupId: groupId,
            positionInGroup: parsed.positionInGroup,
            text: parsed.text,
            explanation: parsed.explanation,
            answers: parsed.answers,
            visuals: groupId == null ? parsed.visuals : const [],
          );
          ok ? inserted++ : skipped++;
        }
      } catch (_) {
        skipped++;
      }
      processed++;
      _emitProgress(onProgress, processed, total, 'Імпорт TXT/MTX');
    }

    _emitProgress(onProgress, processed, total, 'Імпорт завершено');
    return ImportResult(inserted: inserted, skipped: skipped);
  }

  List<String> _splitTemplateBlocks(String content) {
    final lines = const LineSplitter().convert(content);
    final blocks = <String>[];
    final buffer = StringBuffer();

    void push() {
      final text = buffer.toString().trim();
      if (text.isNotEmpty) blocks.add(text);
      buffer.clear();
    }

    for (final raw in lines) {
      final line = raw.trimRight();
      final trimmed = line.trim();
      if (trimmed == '---' || trimmed == '::') {
        push();
      } else if (trimmed.startsWith('::') && trimmed.length > 2) {
        push();
        buffer.writeln('type: ${trimmed.substring(2).trim()}');
      } else {
        buffer.writeln(line);
      }
    }
    push();
    return blocks;
  }

  List<_ParsedTemplateQuestion> _parseTemplateBlock(
    String block, {
    ExamType? defaultExamType,
  }) {
    final map = <String, String>{};
    final commonAnswers = <String, String>{};
    final numberedQuestions = <int, String>{};
    final numberedCorrect = <int, String>{};
    final numberedExplanations = <int, String>{};
    final numberedAnswers = <int, Map<String, String>>{};
    String? correctLabel;

    for (final rawLine in const LineSplitter().convert(block)) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final colon = line.indexOf(':');
      if (colon <= 0) continue;

      final rawKey = line.substring(0, colon).trim();
      var value = line.substring(colon + 1).trim();
      final isMarkedCorrect = rawKey.contains('*') || value.contains('(*)');
      value = value.replaceAll('(*)', '').trim();

      final cleanRawKey = rawKey.replaceAll('*', '').trim();
      final normalized = _normalizeTemplateKey(cleanRawKey);
      final numberedText = _parseNumberedTextKey(cleanRawKey);
      final numberedCorrectKey = _parseNumberedCorrectKey(cleanRawKey);
      final numberedExplanationKey = _parseNumberedExplanationKey(cleanRawKey);
      final numberedAnswer = _parseNumberedAnswerKey(cleanRawKey);
      final commonOption = _parseCommonOptionKey(cleanRawKey);

      if (numberedText != null) {
        numberedQuestions[numberedText] = value;
      } else if (numberedCorrectKey != null) {
        numberedCorrect[numberedCorrectKey] = _normalizeTemplateKey(value);
      } else if (numberedExplanationKey != null) {
        numberedExplanations[numberedExplanationKey] = value;
      } else if (numberedAnswer != null) {
        numberedAnswers
            .putIfAbsent(numberedAnswer.number, () => <String, String>{})[numberedAnswer.label] = value;
      } else if (commonOption != null) {
        commonAnswers[commonOption] = value;
        if (isMarkedCorrect) correctLabel = commonOption;
      } else if (_isAnswerKey(normalized)) {
        commonAnswers[normalized] = value;
        if (isMarkedCorrect) correctLabel = normalized;
      } else if (normalized == 'correct') {
        correctLabel = _normalizeTemplateKey(value);
      } else {
        map[normalized] = value;
      }
    }

    final examType = _readExamType(map['exam'] ?? map['examtype'], defaultExamType);
    final type = QuestionType.fromId(map['type'] ?? 'single');
    final languageCode = EviLanguage.normalizeCode(
          map['language'] ?? map['languagecode'] ?? map['lang'],
        ) ??
        (examType == ExamType.evi ? EviLanguage.english.code : null);
    final groupTitle = map['grouptitle'] ?? map['title'];
    final groupPassage = map['grouppassage'] ?? map['passage'];
    final groupTaskKind = map['taskkind'] ?? map['task'];
    final groupComponent = map['component'] ?? map['groupcomponent'];
    final groupPresentationMode = map['presentationmode'] ?? map['grouppresentationmode'];
    final groupInstructions = map['instructions'] ?? map['groupinstructions'];
    final groupSourceNote = map['sourcenote'] ?? map['groupsourcenote'];
    final visuals = _readVisuals(map);

    if (numberedQuestions.isNotEmpty) {
      final result = <_ParsedTemplateQuestion>[];
      final keys = numberedQuestions.keys.toList()..sort();
      for (final number in keys) {
        final text = (numberedQuestions[number] ?? '').trim();
        final answersMap = numberedAnswers[number] ?? commonAnswers;
        final correct = numberedCorrect[number] ?? correctLabel;
        final explanation = (numberedExplanations[number] ?? map['explanation'] ?? map['why'] ?? '').trim();
        final answers = _buildTemplateAnswers(answersMap, correct);
        if (text.isEmpty) throw Exception('У numbered-блоці немає тексту питання $number.');
        result.add(_ParsedTemplateQuestion(
          examType: examType,
          languageCode: languageCode,
          type: type,
          text: text,
          explanation: explanation,
          groupTitle: groupTitle,
          groupPassage: groupPassage,
          groupTaskKind: groupTaskKind,
          groupComponent: groupComponent,
          groupPresentationMode: groupPresentationMode,
          groupInstructions: groupInstructions,
          groupSourceNote: groupSourceNote,
          positionInGroup: number - 1,
          answers: answers,
          visuals: visuals,
        ));
      }
      return result;
    }

    final text = (map['question'] ?? map['text'] ?? map['left'] ?? '').trim();
    final explanation = (map['explanation'] ?? map['why'] ?? '').trim();
    final answers = _buildTemplateAnswers(commonAnswers, correctLabel);

    if (text.isEmpty) throw Exception('У блоці немає question/text/left.');
    return [
      _ParsedTemplateQuestion(
        examType: examType,
        languageCode: languageCode,
        type: type,
        text: text,
        explanation: explanation,
        groupTitle: groupTitle,
        groupPassage: groupPassage,
        groupTaskKind: groupTaskKind,
        groupComponent: groupComponent,
        groupPresentationMode: groupPresentationMode,
        groupInstructions: groupInstructions,
        groupSourceNote: groupSourceNote,
        answers: answers,
        visuals: visuals,
      ),
    ];
  }

  List<ImportedAnswer> _buildTemplateAnswers(Map<String, String> source, String? correctLabel) {
    final labels = ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H'];
    final answers = <ImportedAnswer>[];
    for (final label in labels) {
      final latin = _latinLabel(label);
      final value = source[label] ?? source[latin];
      if (value == null) continue;
      final isCorrect = correctLabel == label || correctLabel == latin;
      answers.add(ImportedAnswer(label: label, text: value, isCorrect: isCorrect));
    }

    if (answers.length < 2) throw Exception('У блоці має бути мінімум 2 відповіді.');
    if (answers.where((answer) => answer.isCorrect).length != 1) {
      throw Exception('У блоці має бути рівно одна правильна відповідь (* або correct).');
    }
    return answers;
  }

  int? _parseNumberedTextKey(String key) {
    final compact = _compactTemplateKey(key);
    final match = RegExp(r'^(?:question|text|left|q)(\d+)$').firstMatch(compact);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  int? _parseNumberedCorrectKey(String key) {
    final compact = _compactTemplateKey(key);
    final match = RegExp(r'^(?:correct|answer|right)(\d+)$').firstMatch(compact);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  int? _parseNumberedExplanationKey(String key) {
    final compact = _compactTemplateKey(key);
    final match = RegExp(r'^(?:explanation|explain|why)(\d+)$').firstMatch(compact);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  _NumberedAnswerKey? _parseNumberedAnswerKey(String key) {
    final compact = _compactTemplateKey(key);
    final patterns = [
      RegExp(r'^(?:answer|option)?([a-hабвг])(\d+)$'),
      RegExp(r'^(\d+)(?:answer|option)?([a-hабвг])$'),
    ];

    for (final pattern in patterns) {
      final match = pattern.firstMatch(compact);
      if (match == null) continue;
      final first = match.group(1)!;
      final second = match.group(2)!;
      final number = int.tryParse(first) ?? int.tryParse(second);
      final rawLabel = int.tryParse(first) == null ? first : second;
      if (number == null) continue;
      final label = _normalizeTemplateKey(rawLabel);
      if (!_isAnswerKey(label)) continue;
      return _NumberedAnswerKey(number: number, label: label);
    }
    return null;
  }

  String? _parseCommonOptionKey(String key) {
    final compact = _compactTemplateKey(key);
    final match = RegExp(r'^(?:option|answer)([a-hабвг])$').firstMatch(compact);
    if (match == null) return null;
    final label = _normalizeTemplateKey(match.group(1)!);
    return _isAnswerKey(label) ? label : null;
  }

  String _compactTemplateKey(String key) {
    return key
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[\s_\-]'), '')
        .replaceAll('а', 'a')
        .replaceAll('б', 'b')
        .replaceAll('в', 'c')
        .replaceAll('г', 'd');
  }

  Future<ImportResult> _importCsv(
    String content, {
    ExamType? defaultExamType,
    ImportProgressCallback? onProgress,
  }) async {
    final lines = const LineSplitter()
        .convert(content)
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty && !line.startsWith('#'))
        .toList();

    var inserted = 0;
    var skipped = 0;
    var processed = 0;
    var start = 0;
    if (lines.isNotEmpty && lines.first.toLowerCase().contains('question')) {
      start = 1;
    }
    final total = lines.length - start;
    _emitProgress(onProgress, processed, total, 'Підготовка CSV');

    for (var i = start; i < lines.length; i++) {
      final cols = _parseCsvLine(lines[i]);
      if (cols.length < 6) continue;

      try {
        final parsed = _parseCsvQuestion(cols, defaultExamType: defaultExamType);
        int? groupId;
        if ((parsed.groupTitle ?? '').trim().isNotEmpty ||
            (parsed.groupPassage ?? '').trim().isNotEmpty) {
          groupId = await _questionRepository.insertGroup(
            examType: parsed.examType,
            languageCode: parsed.languageCode,
            type: parsed.type,
            title: parsed.groupTitle ?? parsed.type.title,
            passage: parsed.groupPassage ?? '',
          );
        }
        final ok = await _questionRepository.insertQuestion(
          examType: parsed.examType,
          languageCode: parsed.languageCode,
          type: parsed.type,
          groupId: groupId,
          text: parsed.text,
          explanation: parsed.explanation,
          answers: parsed.answers,
        );
        ok ? inserted++ : skipped++;
      } catch (_) {
        skipped++;
      }
      processed++;
      _emitProgress(onProgress, processed, total, 'Імпорт CSV');
    }

    _emitProgress(onProgress, processed, total, 'Імпорт завершено');
    return ImportResult(inserted: inserted, skipped: skipped);
  }

  _ParsedCsvQuestion _parseCsvQuestion(
    List<String> cols, {
    ExamType? defaultExamType,
  }) {
    late final ExamType examType;
    late final QuestionType type;
    String? languageCode;
    late final String text;
    late final List<String> answerTexts;
    late final String explanation;
    String? correctLabel;
    String? groupTitle;
    String? groupPassage;

    if (cols.length >= 12) {
      examType = ExamType.fromId(cols[0].trim());
      languageCode = EviLanguage.normalizeCode(cols[1]);
      type = QuestionType.fromId(cols[2].trim());
      groupTitle = cols[3].trim().isEmpty ? null : cols[3].trim();
      groupPassage = cols[4].trim().isEmpty ? null : cols[4].trim();
      text = cols[5].trim();
      answerTexts = cols.sublist(6, 10);
      correctLabel = _normalizeTemplateKey(cols[10].trim());
      explanation = cols.sublist(11).join(',').trim();
    } else if (cols.length >= 11) {
      examType = ExamType.fromId(cols[0].trim());
      type = QuestionType.fromId(cols[1].trim());
      groupTitle = cols[2].trim().isEmpty ? null : cols[2].trim();
      groupPassage = cols[3].trim().isEmpty ? null : cols[3].trim();
      text = cols[4].trim();
      answerTexts = cols.sublist(5, 9);
      correctLabel = _normalizeTemplateKey(cols[9].trim());
      explanation = cols.sublist(10).join(',').trim();
    } else if (cols.length >= 9) {
      examType = ExamType.fromId(cols[0].trim());
      type = QuestionType.fromId(cols[1].trim());
      text = cols[2].trim();
      answerTexts = cols.sublist(3, 7);
      correctLabel = _normalizeTemplateKey(cols[7].trim());
      explanation = cols.sublist(8).join(',').trim();
    } else if (cols.length >= 8) {
      examType = _readExamType(cols[0], defaultExamType);
      type = QuestionType.fromId(cols[1].trim());
      text = cols[2].trim();
      answerTexts = cols.sublist(3, 7);
      explanation = cols.sublist(7).join(',').trim();
    } else {
      if (defaultExamType == null) {
        throw Exception('Для короткого CSV треба відкрити імпорт з екрана конкретного іспиту.');
      }
      examType = defaultExamType;
      type = QuestionType.single;
      text = cols[0].trim();
      answerTexts = cols.sublist(1, 5);
      explanation = cols.sublist(5).join(',').trim();
    }

    languageCode ??= examType == ExamType.evi ? EviLanguage.english.code : null;

    final labels = ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H'];
    final answers = <ImportedAnswer>[];
    for (var i = 0; i < answerTexts.length; i++) {
      var answerText = answerTexts[i].trim();
      final hasMarker = answerText.contains('(*)');
      answerText = answerText.replaceAll('(*)', '').trim();
      final isCorrect = hasMarker || correctLabel == labels[i] || correctLabel == _latinLabel(labels[i]);
      answers.add(ImportedAnswer(
        label: labels[i],
        text: answerText,
        isCorrect: isCorrect,
      ));
    }

    return _ParsedCsvQuestion(
      examType: examType,
      languageCode: languageCode,
      type: type,
      text: text,
      explanation: explanation,
      answers: answers,
      groupTitle: groupTitle,
      groupPassage: groupPassage,
    );
  }



  int _countJsonQuestions(Object? decoded) {
    if (decoded is List) return decoded.length;
    if (decoded is! Map<String, Object?>) return 0;
    if (decoded['groups'] is List) {
      var total = 0;
      for (final groupRaw in decoded['groups'] as List) {
        if (groupRaw is Map<String, Object?> && groupRaw['questions'] is List) {
          total += (groupRaw['questions'] as List).length;
        }
      }
      if (total > 0) return total;
    }
    if (decoded['questions'] is List) return (decoded['questions'] as List).length;
    if (decoded['questionGroups'] is List && decoded['questions'] is List) {
      return (decoded['questions'] as List).length;
    }
    return 0;
  }

  void _emitProgress(
    ImportProgressCallback? callback,
    int done,
    int total,
    String stage,
  ) {
    callback?.call(ImportProgress(done: done, total: total, stage: stage));
  }

  List<Map<String, Object?>> _readVisualCollection(Object? raw) {
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((item) => item.cast<String, Object?>())
          .toList();
    }
    if (raw is Map) {
      final map = raw.cast<String, Object?>();
      if (map['visuals'] is List) return _readVisuals(map);
      if (map.containsKey('type') || map.containsKey('kind')) return [map];
    }
    return const [];
  }

  List<Map<String, Object?>> _readVisuals(Map<String, Object?> item) {
    final result = <Map<String, Object?>>[];

    final rawVisuals = item['visuals'];
    if (rawVisuals is List) {
      for (final raw in rawVisuals) {
        if (raw is Map) {
          result.add(raw.cast<String, Object?>());
        }
      }
    }

    final rawVisualsJson = item['visuals_json'];
    if (rawVisualsJson is String && rawVisualsJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawVisualsJson);
        if (decoded is List) {
          for (final raw in decoded) {
            if (raw is Map) result.add(raw.cast<String, Object?>());
          }
        }
      } catch (_) {}
    }

    final formula = _textValue(item['formula'] ?? item['latex']);
    if (formula != null) {
      result.add({'type': 'formula', 'value': formula});
    }

    final scheme = _textValue(item['scheme'] ?? item['diagram'] ?? item['schematic']);
    if (scheme != null) {
      result.add({'type': 'scheme', 'value': scheme});
    }

    final image = _textValue(item['image'] ?? item['imagepath'] ?? item['imageurl']);
    final imageBase64 = _textValue(item['imageBase64'] ?? item['image_base64']);
    final imageDataUri = _textValue(item['imageDataUri'] ?? item['image_data_uri']);
    if (image != null || imageBase64 != null || imageDataUri != null) {
      final imageVisual = <String, Object?>{'type': 'image'};
      if (image != null) imageVisual['value'] = image;
      if (imageBase64 != null) imageVisual['dataBase64'] = imageBase64;
      if (imageDataUri != null) imageVisual['dataUri'] = imageDataUri;
      final mime = _textValue(item['imageMimeType'] ?? item['mimeType']);
      final fileName = _textValue(item['imageFileName'] ?? item['fileName']);
      final altText = _textValue(item['imageAlt'] ?? item['altText']);
      if (mime != null) imageVisual['mimeType'] = mime;
      if (fileName != null) imageVisual['fileName'] = fileName;
      if (altText != null) imageVisual['altText'] = altText;
      result.add(imageVisual);
    }

    final table = _textValue(item['table']);
    if (table != null) {
      final parsed = _parseInlineTable(table);
      if (parsed != null) result.add(parsed);
    }

    return result;
  }

  Map<String, Object?>? _parseInlineTable(String raw) {
    final parts = raw
        .split(';')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return null;
    final headers = parts.first.split('|').map((cell) => cell.trim()).toList();
    final rows = parts.skip(1)
        .map((row) => row.split('|').map((cell) => cell.trim()).toList())
        .toList();
    return {'type': 'table', 'headers': headers, 'rows': rows};
  }

  String? _textValue(Object? value) {
    if (value == null) return null;
    final text = '$value'.trim();
    return text.isEmpty ? null : text;
  }

  int? _readInt(Object? value) {
    if (value is int) return value;
    return int.tryParse('${value ?? ''}');
  }

  String? _readLanguageCode(Map<String, Object?> source) {
    return EviLanguage.normalizeCode(
      source['languageCode'] ?? source['language_code'] ?? source['language'] ?? source['lang'],
    );
  }

  String? _resolveLanguageCode(
    ExamType examType,
    Map<String, Object?> source,
  ) {
    final explicit = _readLanguageCode(source);
    if (explicit != null) return explicit;

    return examType == ExamType.evi ? EviLanguage.english.code : null;
  }

  ExamType _readExamType(Object? raw, ExamType? fallback) {
    final value = '${raw ?? ''}'.trim();
    if (value.isEmpty && fallback != null) return fallback;
    return ExamType.fromId(value);
  }

  String _normalizeTemplateKey(String key) {
    final trimmed = key.trim();
    final upper = trimmed.toUpperCase();
    switch (upper) {
      case 'A':
      case 'А':
        return 'A';
      case 'B':
      case 'Б':
        return 'B';
      case 'C':
      case 'В':
        return 'C';
      case 'D':
      case 'Г':
        return 'D';
      case 'E':
      case 'F':
      case 'G':
      case 'H':
        return upper;
      default:
        return trimmed.toLowerCase().replaceAll('_', '').replaceAll('-', '');
    }
  }

  bool _isAnswerKey(String key) => ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H'].contains(key);

  String _latinLabel(String label) => _normalizeTemplateKey(label);

  List<String> _parseCsvLine(String line) {
    final result = <String>[];
    final buffer = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < line.length; i++) {
      final char = line[i];
      if (char == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (char == ',' && !inQuotes) {
        result.add(buffer.toString());
        buffer.clear();
      } else {
        buffer.write(char);
      }
    }
    result.add(buffer.toString());
    return result;
  }
}


class ImportProgress {
  const ImportProgress({
    required this.done,
    required this.total,
    required this.stage,
  });

  final int done;
  final int total;
  final String stage;

  double? get value {
    if (total <= 0) return null;
    return (done.clamp(0, total) / total).toDouble();
  }

  int get percent {
    final current = value;
    if (current == null) return 0;
    return (current * 100).round().clamp(0, 100).toInt();
  }

  int get remaining => total <= 0 ? 0 : (total - done).clamp(0, total).toInt();
}

class ImportResult {
  const ImportResult({
    this.inserted = 0,
    this.skipped = 0,
    this.cancelled = false,
    this.databaseImported = false,
    this.databaseSummary,
  });

  final int inserted;
  final int skipped;
  final bool cancelled;
  final bool databaseImported;
  final PortableDatabaseSummary? databaseSummary;
}

class DatabaseExportResult {
  const DatabaseExportResult({required this.path, required this.summary});

  final String path;
  final PortableDatabaseSummary summary;
}

class _ParsedCsvQuestion {
  const _ParsedCsvQuestion({
    required this.examType,
    this.languageCode,
    required this.type,
    required this.text,
    required this.explanation,
    required this.answers,
    this.visuals = const [],
    this.groupTitle,
    this.groupPassage,
  });

  final ExamType examType;
  final String? languageCode;
  final QuestionType type;
  final String text;
  final String explanation;
  final List<ImportedAnswer> answers;
  final List<Map<String, Object?>> visuals;
  final String? groupTitle;
  final String? groupPassage;
}

class _ParsedTemplateQuestion {
  const _ParsedTemplateQuestion({
    required this.examType,
    this.languageCode,
    required this.type,
    required this.text,
    required this.explanation,
    required this.answers,
    this.visuals = const [],
    this.groupTitle,
    this.groupPassage,
    this.groupTaskKind,
    this.groupComponent,
    this.groupPresentationMode,
    this.groupInstructions,
    this.groupSourceNote,
    this.positionInGroup,
  });

  final ExamType examType;
  final String? languageCode;
  final QuestionType type;
  final String text;
  final String explanation;
  final List<ImportedAnswer> answers;
  final List<Map<String, Object?>> visuals;
  final String? groupTitle;
  final String? groupPassage;
  final String? groupTaskKind;
  final String? groupComponent;
  final String? groupPresentationMode;
  final String? groupInstructions;
  final String? groupSourceNote;
  final int? positionInGroup;
}

class _NumberedAnswerKey {
  const _NumberedAnswerKey({required this.number, required this.label});

  final int number;
  final String label;
}
