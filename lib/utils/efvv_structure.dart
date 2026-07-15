import 'dart:math' as math;

class EfvvSubjectBlueprint {
  const EfvvSubjectBlueprint({
    required this.code,
    required this.title,
    required this.shortTitle,
    required this.programYear,
    required this.blueprintVersion,
    required this.selectionStrategy,
    required this.sections,
    required this.sourceTitle,
    required this.sourceUrl,
    this.questionCount = 140,
    this.durationSeconds = 10800,
    this.optionCount = 4,
  });

  final String code;
  final String title;
  final String shortTitle;
  final int programYear;
  final String blueprintVersion;
  final String selectionStrategy;
  final List<EfvvSectionBlueprint> sections;
  final String sourceTitle;
  final String sourceUrl;
  final int questionCount;
  final int durationSeconds;
  final int optionCount;

  bool get usesWeightRanges => selectionStrategy == 'weight_ranges';

  Map<String, int> allocateQuestionCounts() {
    if (!usesWeightRanges) return const {};
    return EfvvQuotaAllocator.allocate(
      total: questionCount,
      sections: sections,
    );
  }
}

class EfvvSectionBlueprint {
  const EfvvSectionBlueprint({
    required this.code,
    required this.title,
    required this.sortOrder,
    required this.topics,
    this.description = '',
    this.weightMin,
    this.weightMax,
  });

  final String code;
  final String title;
  final String description;
  final double? weightMin;
  final double? weightMax;
  final int sortOrder;
  final List<EfvvTopicBlueprint> topics;
}

class EfvvTopicBlueprint {
  const EfvvTopicBlueprint({
    required this.code,
    required this.title,
    required this.sortOrder,
    this.description = '',
  });

  final String code;
  final String title;
  final String description;
  final int sortOrder;
}

class EfvvQuotaAllocator {
  const EfvvQuotaAllocator._();

  static Map<String, int> allocate({
    required int total,
    required List<EfvvSectionBlueprint> sections,
  }) {
    if (total <= 0 || sections.isEmpty) {
      throw const FormatException('Некоректний blueprint ЄФВВ.');
    }
    final minimums = <int>[];
    final maximums = <int>[];
    final targets = <double>[];
    for (final section in sections) {
      final minWeight = section.weightMin;
      final maxWeight = section.weightMax;
      if (minWeight == null || maxWeight == null || minWeight > maxWeight) {
        throw FormatException(
          'Розділ «${section.title}» не має коректного офіційного діапазону.',
        );
      }
      minimums.add((total * minWeight / 100).ceil());
      maximums.add((total * maxWeight / 100).floor());
      targets.add(total * (minWeight + maxWeight) / 200);
    }
    if (minimums.reduce((a, b) => a + b) > total ||
        maximums.reduce((a, b) => a + b) < total) {
      throw const FormatException(
        'Офіційні діапазони не дозволяють сформувати точну кількість завдань.',
      );
    }

    final result = List<int>.from(minimums);
    while (result.reduce((a, b) => a + b) < total) {
      var selectedIndex = -1;
      var selectedNeed = -double.infinity;
      var selectedSpare = -1;
      for (var index = 0; index < result.length; index++) {
        if (result[index] >= maximums[index]) continue;
        final need = targets[index] - result[index];
        final spare = maximums[index] - result[index];
        if (need > selectedNeed ||
            (need == selectedNeed && spare > selectedSpare)) {
          selectedIndex = index;
          selectedNeed = need;
          selectedSpare = spare;
        }
      }
      if (selectedIndex < 0) {
        throw const FormatException('Не вдалося розподілити квоти ЄФВВ.');
      }
      result[selectedIndex] += 1;
    }
    return {
      for (var index = 0; index < sections.length; index++)
        sections[index].code: result[index],
    };
  }

  static bool isWithinRange({
    required int count,
    required int total,
    required double minWeight,
    required double maxWeight,
  }) {
    final minCount = (total * minWeight / 100).ceil();
    final maxCount = (total * maxWeight / 100).floor();
    return count >= minCount && count <= maxCount;
  }
}

class EfvvStructure {
  const EfvvStructure._();

  static const questionCount = 140;
  static const durationSeconds = 180 * 60;
  static const optionCount = 4;
  static const sourceTitle = 'МОН України — затверджені програми ЄФВВ';
  static const sourceUrl =
      'https://mon.gov.ua/osvita-2/vishcha-osvita-ta-osvita-doroslikh/yevi-ta-iefvv/yedyne-fakhove-vstupne-vyprobuvannia-iefvv/zatverdzheni-programi-efvv';

  static const subjects = <EfvvSubjectBlueprint>[
    EfvvSubjectBlueprint(
      code: 'accounting_finance',
      title: 'Облік та фінанси',
      shortTitle: 'Облік і фінанси',
      programYear: 2025,
      blueprintVersion: 'accounting_finance_2025_v1',
      selectionStrategy: 'weight_ranges',
      sourceTitle: sourceTitle,
      sourceUrl: sourceUrl,
      sections: [
        EfvvSectionBlueprint(code: 'af_reporting', title: 'Фінансова звітність підприємств за НП(С)БО', sortOrder: 1, weightMin: 8, weightMax: 12, topics: [EfvvTopicBlueprint(code: 'af_reporting_forms', title: 'Склад і форми фінансової звітності', sortOrder: 1), EfvvTopicBlueprint(code: 'af_reporting_recognition', title: 'Визнання, оцінка та розкриття статей', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'af_analysis', title: 'Фінансовий аналіз', sortOrder: 2, weightMin: 8, weightMax: 12, topics: [EfvvTopicBlueprint(code: 'af_analysis_ratios', title: 'Показники фінансового стану', sortOrder: 1), EfvvTopicBlueprint(code: 'af_analysis_results', title: 'Аналіз результатів і грошових потоків', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'af_taxation', title: 'Оподаткування', sortOrder: 3, weightMin: 8, weightMax: 12, topics: [EfvvTopicBlueprint(code: 'af_taxation_direct', title: 'Прямі податки', sortOrder: 1), EfvvTopicBlueprint(code: 'af_taxation_indirect', title: 'Непрямі податки та адміністрування', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'af_budget_tax', title: 'Бюджетна та податкова система', sortOrder: 4, weightMin: 8, weightMax: 12, topics: [EfvvTopicBlueprint(code: 'af_budget_system', title: 'Бюджетна система і бюджетний процес', sortOrder: 1), EfvvTopicBlueprint(code: 'af_tax_system', title: 'Податкова система держави', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'af_financial_accounting', title: 'Фінансовий облік за НП(С)БО', sortOrder: 5, weightMin: 13, weightMax: 17, topics: [EfvvTopicBlueprint(code: 'af_accounting_assets', title: 'Облік активів', sortOrder: 1), EfvvTopicBlueprint(code: 'af_accounting_liabilities', title: 'Облік капіталу, зобов’язань, доходів і витрат', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'af_management_accounting', title: 'Управлінський облік', sortOrder: 6, weightMin: 13, weightMax: 17, topics: [EfvvTopicBlueprint(code: 'af_costs', title: 'Класифікація та калькулювання витрат', sortOrder: 1), EfvvTopicBlueprint(code: 'af_decisions', title: 'Бюджетування й управлінські рішення', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'af_corporate_finance', title: 'Корпоративні фінанси', sortOrder: 7, weightMin: 13, weightMax: 17, topics: [EfvvTopicBlueprint(code: 'af_value_capital', title: 'Вартість грошей і капіталу', sortOrder: 1), EfvvTopicBlueprint(code: 'af_investment_financing', title: 'Інвестиційні та фінансові рішення', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'af_markets', title: 'Банківська справа, страхування та фондовий ринок', sortOrder: 8, weightMin: 13, weightMax: 17, topics: [EfvvTopicBlueprint(code: 'af_banking_insurance', title: 'Банківські й страхові операції', sortOrder: 1), EfvvTopicBlueprint(code: 'af_stock_market', title: 'Цінні папери та фондовий ринок', sortOrder: 2)]),
      ],
    ),
    EfvvSubjectBlueprint(
      code: 'management_administration', title: 'Управління та адміністрування', shortTitle: 'Управління', programYear: 2022, blueprintVersion: 'management_administration_2022_v1', selectionStrategy: 'weight_ranges', sourceTitle: sourceTitle, sourceUrl: sourceUrl,
      sections: [
        EfvvSectionBlueprint(code: 'ma_management', title: 'Менеджмент', sortOrder: 1, weightMin: 33, weightMax: 35, topics: [EfvvTopicBlueprint(code: 'ma_management_functions', title: 'Функції та методи менеджменту', sortOrder: 1), EfvvTopicBlueprint(code: 'ma_management_organization', title: 'Організація, лідерство і контроль', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'ma_marketing', title: 'Маркетинг', sortOrder: 2, weightMin: 32, weightMax: 34, topics: [EfvvTopicBlueprint(code: 'ma_marketing_research', title: 'Маркетингові дослідження і сегментація', sortOrder: 1), EfvvTopicBlueprint(code: 'ma_marketing_mix', title: 'Маркетинговий комплекс', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'ma_entrepreneurship', title: 'Підприємництво', sortOrder: 3, weightMin: 32, weightMax: 34, topics: [EfvvTopicBlueprint(code: 'ma_business_model', title: 'Підприємницька ідея та бізнес-модель', sortOrder: 1), EfvvTopicBlueprint(code: 'ma_business_operations', title: 'Організація і розвиток підприємства', sortOrder: 2)]),
      ],
    ),
    EfvvSubjectBlueprint(
      code: 'law_international_law', title: 'Право та міжнародне право', shortTitle: 'Право', programYear: 2022, blueprintVersion: 'law_international_law_2022_v1', selectionStrategy: 'topic_coverage', sourceTitle: sourceTitle, sourceUrl: sourceUrl,
      sections: [
        EfvvSectionBlueprint(code: 'law_constitutional', title: 'Конституційне право України', sortOrder: 1, topics: [EfvvTopicBlueprint(code: 'law_constitutional_order', title: 'Конституційний лад і права людини', sortOrder: 1), EfvvTopicBlueprint(code: 'law_public_power', title: 'Органи публічної влади', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'law_administrative', title: 'Адміністративне право та адміністративне судочинство', sortOrder: 2, topics: [EfvvTopicBlueprint(code: 'law_admin_relations', title: 'Адміністративно-правові відносини', sortOrder: 1), EfvvTopicBlueprint(code: 'law_admin_justice', title: 'Адміністративний процес і судочинство', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'law_civil', title: 'Цивільне право України', sortOrder: 3, topics: [EfvvTopicBlueprint(code: 'law_civil_general', title: 'Загальні положення та речове право', sortOrder: 1), EfvvTopicBlueprint(code: 'law_obligations', title: 'Зобов’язальне і спадкове право', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'law_civil_procedure', title: 'Цивільне процесуальне право України', sortOrder: 4, topics: [EfvvTopicBlueprint(code: 'law_civil_jurisdiction', title: 'Цивільна юрисдикція та учасники процесу', sortOrder: 1), EfvvTopicBlueprint(code: 'law_civil_proceedings', title: 'Стадії цивільного судочинства', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'law_criminal', title: 'Кримінальне право України', sortOrder: 5, topics: [EfvvTopicBlueprint(code: 'law_criminal_general', title: 'Загальна частина кримінального права', sortOrder: 1), EfvvTopicBlueprint(code: 'law_criminal_offences', title: 'Кримінальні правопорушення та кваліфікація', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'law_criminal_procedure', title: 'Кримінальне процесуальне право України', sortOrder: 6, topics: [EfvvTopicBlueprint(code: 'law_criminal_process_general', title: 'Засади й учасники кримінального провадження', sortOrder: 1), EfvvTopicBlueprint(code: 'law_criminal_process_stages', title: 'Досудове та судове провадження', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'law_public_international', title: 'Міжнародне публічне право', sortOrder: 7, topics: [EfvvTopicBlueprint(code: 'law_international_sources', title: 'Джерела, суб’єкти та відповідальність', sortOrder: 1), EfvvTopicBlueprint(code: 'law_international_security', title: 'Територія, безпека і міжнародні організації', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'law_human_rights', title: 'Міжнародний захист прав людини', sortOrder: 8, topics: [EfvvTopicBlueprint(code: 'law_hr_universal', title: 'Універсальні механізми захисту', sortOrder: 1), EfvvTopicBlueprint(code: 'law_hr_european', title: 'Європейська система захисту прав людини', sortOrder: 2)]),
      ],
    ),
    EfvvSubjectBlueprint(
      code: 'information_technology', title: 'Інформаційні технології', shortTitle: 'ІТ', programYear: 2025, blueprintVersion: 'information_technology_2025_v1', selectionStrategy: 'weight_ranges', sourceTitle: sourceTitle, sourceUrl: sourceUrl,
      sections: [
        EfvvSectionBlueprint(code: 'it_algorithms', title: 'Алгоритми та обчислювальна складність', sortOrder: 1, weightMin: 8, weightMax: 12, topics: [EfvvTopicBlueprint(code: 'it_algorithms_structures', title: 'Алгоритми й структури даних', sortOrder: 1), EfvvTopicBlueprint(code: 'it_algorithms_complexity', title: 'Оцінювання складності', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'it_architecture', title: 'Архітектура обчислювальних систем', sortOrder: 2, weightMin: 8, weightMax: 10, topics: [EfvvTopicBlueprint(code: 'it_architecture_cpu', title: 'Процесор, пам’ять і введення-виведення', sortOrder: 1), EfvvTopicBlueprint(code: 'it_architecture_representation', title: 'Подання даних і машинні обчислення', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'it_databases', title: 'Бази та сховища даних', sortOrder: 3, weightMin: 10, weightMax: 14, topics: [EfvvTopicBlueprint(code: 'it_databases_relational', title: 'Реляційна модель і SQL', sortOrder: 1), EfvvTopicBlueprint(code: 'it_databases_design', title: 'Проєктування, транзакції та сховища', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'it_software_engineering', title: 'Інженерія систем і програмного забезпечення', sortOrder: 4, weightMin: 10, weightMax: 14, topics: [EfvvTopicBlueprint(code: 'it_se_requirements', title: 'Вимоги, моделювання та архітектура', sortOrder: 1), EfvvTopicBlueprint(code: 'it_se_quality', title: 'Тестування, якість і життєвий цикл', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'it_cybersecurity', title: 'Кібербезпека та захист інформації', sortOrder: 5, weightMin: 8, weightMax: 10, topics: [EfvvTopicBlueprint(code: 'it_security_principles', title: 'Властивості та моделі безпеки', sortOrder: 1), EfvvTopicBlueprint(code: 'it_security_controls', title: 'Криптографічні й організаційні засоби', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'it_math', title: 'Прикладна математика', sortOrder: 6, weightMin: 16, weightMax: 18, topics: [EfvvTopicBlueprint(code: 'it_math_discrete', title: 'Дискретна математика та логіка', sortOrder: 1), EfvvTopicBlueprint(code: 'it_math_probability', title: 'Ймовірність, статистика й оптимізація', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'it_networks', title: 'Комп’ютерні мережі та обмін даними', sortOrder: 7, weightMin: 5, weightMax: 7, topics: [EfvvTopicBlueprint(code: 'it_network_models', title: 'Моделі й протоколи мереж', sortOrder: 1), EfvvTopicBlueprint(code: 'it_network_addressing', title: 'Адресація, маршрутизація та сервіси', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'it_operating_systems', title: 'Операційні системи', sortOrder: 8, weightMin: 8, weightMax: 10, topics: [EfvvTopicBlueprint(code: 'it_os_processes', title: 'Процеси, потоки та синхронізація', sortOrder: 1), EfvvTopicBlueprint(code: 'it_os_memory_files', title: 'Пам’ять, файлові системи й ресурси', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'it_programming', title: 'Основи мов програмування', sortOrder: 9, weightMin: 8, weightMax: 10, topics: [EfvvTopicBlueprint(code: 'it_programming_paradigms', title: 'Парадигми, типи й абстракції', sortOrder: 1), EfvvTopicBlueprint(code: 'it_programming_semantics', title: 'Семантика, модулі та обробка помилок', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'it_ai', title: 'Штучний інтелект', sortOrder: 10, weightMin: 6, weightMax: 8, topics: [EfvvTopicBlueprint(code: 'it_ai_search', title: 'Пошук, подання знань і міркування', sortOrder: 1), EfvvTopicBlueprint(code: 'it_ai_learning', title: 'Машинне навчання й оцінювання моделей', sortOrder: 2)]),
      ],
    ),
    EfvvSubjectBlueprint(
      code: 'economics_international', title: 'Економіка та міжнародна економіка', shortTitle: 'Економіка', programYear: 2025, blueprintVersion: 'economics_international_2025_v1', selectionStrategy: 'weight_ranges', sourceTitle: sourceTitle, sourceUrl: sourceUrl,
      sections: [
        EfvvSectionBlueprint(code: 'eco_micro', title: 'Мікроекономіка', sortOrder: 1, weightMin: 19, weightMax: 21, topics: [EfvvTopicBlueprint(code: 'eco_micro_market', title: 'Попит, пропозиція та ринкова рівновага', sortOrder: 1), EfvvTopicBlueprint(code: 'eco_micro_firm', title: 'Поведінка споживача і фірми', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'eco_macro', title: 'Макроекономіка', sortOrder: 2, weightMin: 19, weightMax: 21, topics: [EfvvTopicBlueprint(code: 'eco_macro_indicators', title: 'Макроекономічні показники й цикли', sortOrder: 1), EfvvTopicBlueprint(code: 'eco_macro_policy', title: 'Фіскальна та монетарна політика', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'eco_enterprise', title: 'Економіка підприємства', sortOrder: 3, weightMin: 29, weightMax: 31, topics: [EfvvTopicBlueprint(code: 'eco_enterprise_resources', title: 'Ресурси, витрати та результати підприємства', sortOrder: 1), EfvvTopicBlueprint(code: 'eco_enterprise_planning', title: 'Планування, ефективність та інвестиції', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'eco_international', title: 'Міжнародні економічні відносини', sortOrder: 4, weightMin: 29, weightMax: 31, topics: [EfvvTopicBlueprint(code: 'eco_trade', title: 'Міжнародна торгівля та політика', sortOrder: 1), EfvvTopicBlueprint(code: 'eco_finance_integration', title: 'Міжнародні фінанси та інтеграція', sortOrder: 2)]),
      ],
    ),
    EfvvSubjectBlueprint(
      code: 'politics_international_relations', title: 'Політологія та міжнародні відносини', shortTitle: 'Політологія', programYear: 2025, blueprintVersion: 'politics_international_relations_2025_v1', selectionStrategy: 'weight_ranges', sourceTitle: sourceTitle, sourceUrl: sourceUrl,
      sections: [
        EfvvSectionBlueprint(code: 'pol_thought', title: 'Історія політичної думки', sortOrder: 1, weightMin: 8, weightMax: 10, topics: [EfvvTopicBlueprint(code: 'pol_thought_classic', title: 'Класична політична думка', sortOrder: 1), EfvvTopicBlueprint(code: 'pol_thought_modern', title: 'Модерні політичні концепції', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'pol_theory', title: 'Теорія політики', sortOrder: 2, weightMin: 15, weightMax: 19, topics: [EfvvTopicBlueprint(code: 'pol_power', title: 'Влада, легітимність та політична система', sortOrder: 1), EfvvTopicBlueprint(code: 'pol_ideologies', title: 'Ідеології та політична культура', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'pol_institutions', title: 'Політичні інститути та процеси', sortOrder: 3, weightMin: 18, weightMax: 28, topics: [EfvvTopicBlueprint(code: 'pol_state_parties', title: 'Держава, партії та групи інтересів', sortOrder: 1), EfvvTopicBlueprint(code: 'pol_elections_process', title: 'Вибори, режими та політичні процеси', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'pol_ir_theory', title: 'Теорія міжнародних відносин', sortOrder: 4, weightMin: 17, weightMax: 21, topics: [EfvvTopicBlueprint(code: 'pol_ir_approaches', title: 'Теоретичні підходи до міжнародних відносин', sortOrder: 1), EfvvTopicBlueprint(code: 'pol_ir_security', title: 'Міжнародна безпека та конфлікти', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'pol_ua_foreign', title: 'Зовнішня політика України', sortOrder: 5, weightMin: 17, weightMax: 27, topics: [EfvvTopicBlueprint(code: 'pol_ua_principles', title: 'Засади й інституції зовнішньої політики', sortOrder: 1), EfvvTopicBlueprint(code: 'pol_ua_relations', title: 'Європейська інтеграція та двосторонні відносини', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'pol_world_order', title: 'Світовий порядок і геополітика', sortOrder: 6, weightMin: 8, weightMax: 10, topics: [EfvvTopicBlueprint(code: 'pol_world_system', title: 'Трансформації світового порядку', sortOrder: 1), EfvvTopicBlueprint(code: 'pol_geopolitics', title: 'Геополітичні концепції та регіони', sortOrder: 2)]),
      ],
    ),
    EfvvSubjectBlueprint(
      code: 'psychology_sociology', title: 'Психологія та соціологія', shortTitle: 'Психологія і соціологія', programYear: 2022, blueprintVersion: 'psychology_sociology_2022_v1', selectionStrategy: 'weight_ranges', sourceTitle: sourceTitle, sourceUrl: sourceUrl,
      sections: [
        EfvvSectionBlueprint(code: 'ps_foundations', title: 'Основи психології та соціології', sortOrder: 1, weightMin: 14, weightMax: 16, topics: [EfvvTopicBlueprint(code: 'ps_subject_categories', title: 'Предмет, категорії та функції наук', sortOrder: 1), EfvvTopicBlueprint(code: 'ps_person_society', title: 'Особистість, група і суспільство', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'ps_history_theory', title: 'Історія і теорія психології та соціології', sortOrder: 2, weightMin: 14, weightMax: 16, topics: [EfvvTopicBlueprint(code: 'ps_history_schools', title: 'Історичні школи та напрями', sortOrder: 1), EfvvTopicBlueprint(code: 'ps_modern_theories', title: 'Сучасні психологічні й соціологічні теорії', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'ps_methods', title: 'Методи психології та соціології', sortOrder: 3, weightMin: 19, weightMax: 21, topics: [EfvvTopicBlueprint(code: 'ps_research_design', title: 'Дизайн і етика дослідження', sortOrder: 1), EfvvTopicBlueprint(code: 'ps_data_methods', title: 'Методи збору й аналізу даних', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'ps_applied', title: 'Прикладні аспекти психології та соціології', sortOrder: 4, weightMin: 29, weightMax: 31, topics: [EfvvTopicBlueprint(code: 'ps_applied_individual', title: 'Психологічне консультування та розвиток', sortOrder: 1), EfvvTopicBlueprint(code: 'ps_applied_social', title: 'Соціальні проблеми, організації та комунікація', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'ps_society_dimensions', title: 'Психологічні та соціологічні виміри суспільства', sortOrder: 5, weightMin: 19, weightMax: 21, topics: [EfvvTopicBlueprint(code: 'ps_identity_inequality', title: 'Ідентичність, нерівність і стратифікація', sortOrder: 1), EfvvTopicBlueprint(code: 'ps_change_mass', title: 'Соціальні зміни та масова поведінка', sortOrder: 2)]),
      ],
    ),
    EfvvSubjectBlueprint(
      code: 'pedagogy_psychology', title: 'Педагогіка та психологія', shortTitle: 'Педагогіка', programYear: 2024, blueprintVersion: 'pedagogy_psychology_2024_v1', selectionStrategy: 'weight_ranges', sourceTitle: sourceTitle, sourceUrl: sourceUrl,
      sections: [
        EfvvSectionBlueprint(code: 'pp_foundations', title: 'Основи педагогіки та психології', sortOrder: 1, weightMin: 13, weightMax: 17, topics: [EfvvTopicBlueprint(code: 'pp_categories', title: 'Основні поняття та категорії', sortOrder: 1), EfvvTopicBlueprint(code: 'pp_personality', title: 'Особистість, діяльність і спілкування', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'pp_history_theory', title: 'Історія і теорія педагогіки та психології', sortOrder: 2, weightMin: 20, weightMax: 30, topics: [EfvvTopicBlueprint(code: 'pp_history', title: 'Історія педагогічної та психологічної думки', sortOrder: 1), EfvvTopicBlueprint(code: 'pp_theories', title: 'Теорії навчання, виховання та розвитку', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'pp_methods', title: 'Методи дослідження у педагогіці та психології', sortOrder: 3, weightMin: 13, weightMax: 17, topics: [EfvvTopicBlueprint(code: 'pp_methodology', title: 'Методологія і планування дослідження', sortOrder: 1), EfvvTopicBlueprint(code: 'pp_measurement', title: 'Спостереження, експеримент і вимірювання', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'pp_applied', title: 'Прикладні психолого-педагогічні засади освіти, навчання, виховання та розвитку особистості', sortOrder: 4, weightMin: 40, weightMax: 50, topics: [EfvvTopicBlueprint(code: 'pp_learning', title: 'Організація навчання та оцінювання', sortOrder: 1), EfvvTopicBlueprint(code: 'pp_upbringing_support', title: 'Виховання, розвиток та психолого-педагогічний супровід', sortOrder: 2)]),
      ],
    ),
    EfvvSubjectBlueprint(
      code: 'linguistics', title: 'Мовознавство', shortTitle: 'Мовознавство', programYear: 2025, blueprintVersion: 'linguistics_2025_v1', selectionStrategy: 'weight_ranges', sourceTitle: sourceTitle, sourceUrl: sourceUrl,
      sections: [
        EfvvSectionBlueprint(code: 'ling_science', title: 'Мовознавство як наука', sortOrder: 1, weightMin: 8, weightMax: 12, topics: [EfvvTopicBlueprint(code: 'ling_object_methods', title: 'Об’єкт, предмет і методи мовознавства', sortOrder: 1), EfvvTopicBlueprint(code: 'ling_disciplines', title: 'Галузі та напрями мовознавства', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'ling_language_speech_society', title: 'Мова, мовлення, суспільство', sortOrder: 2, weightMin: 15, weightMax: 25, topics: [EfvvTopicBlueprint(code: 'ling_language_functions', title: 'Природа, функції та форми існування мови', sortOrder: 1), EfvvTopicBlueprint(code: 'ling_sociolinguistics', title: 'Мовна варіативність і соціолінгвістика', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'ling_system', title: 'Системно-структурна організація мови', sortOrder: 3, weightMin: 35, weightMax: 45, topics: [EfvvTopicBlueprint(code: 'ling_levels', title: 'Фонетичний, лексичний і граматичний рівні', sortOrder: 1), EfvvTopicBlueprint(code: 'ling_units_relations', title: 'Мовні одиниці, категорії та відношення', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'ling_stylistics', title: 'Стилістика', sortOrder: 4, weightMin: 25, weightMax: 35, topics: [EfvvTopicBlueprint(code: 'ling_styles', title: 'Функціональні стилі та стилістичні норми', sortOrder: 1), EfvvTopicBlueprint(code: 'ling_expressive_means', title: 'Експресивні засоби й аналіз тексту', sortOrder: 2)]),
      ],
    ),
    EfvvSubjectBlueprint(
      code: 'art_history', title: 'Історія мистецтва', shortTitle: 'Історія мистецтва', programYear: 2025, blueprintVersion: 'art_history_2025_v1', selectionStrategy: 'weight_ranges', sourceTitle: sourceTitle, sourceUrl: sourceUrl,
      sections: [
        EfvvSectionBlueprint(code: 'art_theory', title: 'Теоретичний розділ', sortOrder: 1, weightMin: 3.5, weightMax: 4.5, topics: [EfvvTopicBlueprint(code: 'art_categories', title: 'Види, жанри та мова мистецтва', sortOrder: 1), EfvvTopicBlueprint(code: 'art_analysis', title: 'Аналіз і атрибуція твору', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'art_prehistoric', title: 'Мистецтво первісної доби', sortOrder: 2, weightMin: 3.5, weightMax: 4.5, topics: [EfvvTopicBlueprint(code: 'art_paleolithic', title: 'Палеоліт і мезоліт', sortOrder: 1), EfvvTopicBlueprint(code: 'art_neolithic', title: 'Неоліт, енеоліт і ранні культури', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'art_ancient', title: 'Мистецтво Стародавнього світу', sortOrder: 3, weightMin: 14, weightMax: 18, topics: [EfvvTopicBlueprint(code: 'art_ancient_east', title: 'Стародавній Схід', sortOrder: 1), EfvvTopicBlueprint(code: 'art_classical', title: 'Антична Греція та Рим', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'art_medieval', title: 'Мистецтво Середньовіччя', sortOrder: 4, weightMin: 11, weightMax: 15, topics: [EfvvTopicBlueprint(code: 'art_byzantine_kyivan', title: 'Візантія та мистецтво Русі-України', sortOrder: 1), EfvvTopicBlueprint(code: 'art_roman_gothic', title: 'Романське й готичне мистецтво', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'art_renaissance', title: 'Мистецтво Відродження', sortOrder: 5, weightMin: 15, weightMax: 19, topics: [EfvvTopicBlueprint(code: 'art_italian_renaissance', title: 'Італійське Відродження', sortOrder: 1), EfvvTopicBlueprint(code: 'art_northern_renaissance', title: 'Північне та українське Відродження', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'art_16_mid19', title: 'Мистецтво XVI — середини XIX століття', sortOrder: 6, weightMin: 15, weightMax: 25, topics: [EfvvTopicBlueprint(code: 'art_baroque_classicism', title: 'Бароко, рококо та класицизм', sortOrder: 1), EfvvTopicBlueprint(code: 'art_romanticism_realism', title: 'Романтизм і реалізм', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'art_late19_early20', title: 'Мистецтво другої половини XIX — початку XX століття', sortOrder: 7, weightMin: 11, weightMax: 15, topics: [EfvvTopicBlueprint(code: 'art_impressionism', title: 'Імпресіонізм і постімпресіонізм', sortOrder: 1), EfvvTopicBlueprint(code: 'art_modern_avantgarde', title: 'Модерн і ранній авангард', sortOrder: 2)]),
        EfvvSectionBlueprint(code: 'art_late20_21', title: 'Мистецтво другої половини XX — початку XXI століття', sortOrder: 8, weightMin: 11, weightMax: 15, topics: [EfvvTopicBlueprint(code: 'art_postwar', title: 'Повоєнний модернізм і неоавангард', sortOrder: 1), EfvvTopicBlueprint(code: 'art_contemporary', title: 'Постмодернізм і сучасне мистецтво', sortOrder: 2)]),
      ],
    ),
  ];

  static EfvvSubjectBlueprint? byCode(String? code) {
    if (code == null) return null;
    for (final subject in subjects) {
      if (subject.code == code) return subject;
    }
    return null;
  }

  static int maxCompleteSets({
    required EfvvSubjectBlueprint subject,
    required Map<String, int> availableBySection,
    required int totalAvailable,
    required bool hasAllTopics,
  }) {
    if (!hasAllTopics || totalAvailable < subject.questionCount) return 0;
    if (!subject.usesWeightRanges) {
      return totalAvailable ~/ subject.questionCount;
    }
    final allocation = subject.allocateQuestionCounts();
    var result = totalAvailable ~/ subject.questionCount;
    for (final entry in allocation.entries) {
      final required = math.max(1, entry.value);
      result = math.min(result, (availableBySection[entry.key] ?? 0) ~/ required);
    }
    return result;
  }
}
