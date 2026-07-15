import 'package:flutter/material.dart';

import 'package:mentorix/utils/exam_config.dart';
import 'package:mentorix/screens/exam_screen.dart';
import 'package:mentorix/screens/evi_language_screen.dart';
import 'package:mentorix/screens/efvv_subject_screen.dart';
import 'package:mentorix/widgets/global_app_bar_actions.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            title: const Text('Mentorix'),
            actions: const [GlobalAppBarActions()],
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                Builder(
                  builder: (context) {
                    final scheme = Theme.of(context).colorScheme;
                    return Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [scheme.primary, scheme.secondary],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(30),
                    boxShadow: [
                      BoxShadow(
                        color: scheme.primary.withOpacity(0.22),
                        blurRadius: 26,
                        offset: const Offset(0, 14),
                      ),
                    ],
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Підготовка до вступних іспитів',
                        style: TextStyle(color: Colors.white, fontSize: 29, fontWeight: FontWeight.w900, height: 1.05),
                      ),
                      SizedBox(height: 10),
                      Text(
                        'ЄВІ, ТЗНК та ЄФВВ: тести, історія спроб, помилки, повторення та імпорт власної бази.',
                        style: TextStyle(color: Colors.white70, fontSize: 15, height: 1.35),
                      ),
                    ],
                  ),
                );
                  },
                ),
                const SizedBox(height: 22),
                for (final exam in ExamType.values) _ExamCard(examType: exam),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExamCard extends StatelessWidget {
  const _ExamCard({required this.examType});

  final ExamType examType;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => examType == ExamType.evi
                ? const EviLanguageScreen()
                : examType == ExamType.efvv
                    ? const EfvvSubjectScreen()
                    : ExamScreen(examType: examType),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: accent.withOpacity(0.13),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(_icon(examType), size: 31, color: accent),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      examType.shortTitle,
                      style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      examType.fullTitle,
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.25),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        _MiniChip(text: '${examType.durationMinutes} хв'),
                        _MiniChip(text: _formula(examType)),
                      ],
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }

  IconData _icon(ExamType type) {
    switch (type) {
      case ExamType.evi:
        return Icons.language_rounded;
      case ExamType.tznk:
        return Icons.extension_rounded;
      case ExamType.efvv:
        return Icons.menu_book_rounded;
    }
  }

  String _formula(ExamType type) {
    switch (type) {
      case ExamType.evi:
        return '4 мови · 30';
      case ExamType.tznk:
        return '4+23';
      case ExamType.efvv:
        return '140';
    }
  }
}

class _MiniChip extends StatelessWidget {
  const _MiniChip({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
    );
  }
}
