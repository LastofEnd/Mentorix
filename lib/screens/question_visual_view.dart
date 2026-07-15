import 'dart:io' as io;

import 'package:flutter/material.dart';

import 'package:mentorix/models/question_visual.dart';

class QuestionVisualCardView extends StatelessWidget {
  const QuestionVisualCardView({
    super.key,
    required this.visual,
    this.compact = false,
  });

  final QuestionVisual visual;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final title = visual.title?.trim();
    final showTitle = visual.type != 'image' && title != null && title.isNotEmpty;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 12 : 14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(compact ? 14 : 18),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showTitle) ...[
            Text(title!, style: const TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
          ],
          _QuestionVisualBody(visual: visual, compact: compact),
        ],
      ),
    );
  }
}

class _QuestionVisualBody extends StatelessWidget {
  const _QuestionVisualBody({required this.visual, required this.compact});

  final QuestionVisual visual;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    switch (visual.type) {
      case 'table':
        return _ScrollableVisualTable(visual: visual, compact: compact);
      case 'formula':
        return _TextVisualBox(
          value: visual.value ?? '',
          centered: true,
          monospace: true,
          prominent: true,
        );
      case 'image':
        return _ZoomableImage(visual: visual, compact: compact);
      case 'scheme':
        return _TextVisualBox(
          value: visual.value ?? '',
          monospace: true,
        );
      default:
        return _TextVisualBox(value: visual.value ?? '');
    }
  }
}

class _TextVisualBox extends StatelessWidget {
  const _TextVisualBox({
    required this.value,
    this.centered = false,
    this.monospace = false,
    this.prominent = false,
  });

  final String value;
  final bool centered;
  final bool monospace;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: SelectableText(
        value,
        textAlign: centered ? TextAlign.center : TextAlign.start,
        style: TextStyle(
          fontFamily: monospace ? 'monospace' : null,
          fontSize: prominent ? 18 : null,
          fontWeight: prominent ? FontWeight.w800 : null,
          height: 1.35,
        ),
      ),
    );
  }
}

class _ZoomableImage extends StatelessWidget {
  const _ZoomableImage({required this.visual, required this.compact});

  final QuestionVisual visual;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final previewHeight = (screenWidth * (compact ? 0.62 : 0.72))
        .clamp(
          compact ? 210.0 : 240.0,
          compact ? 320.0 : 390.0,
        )
        .toDouble();

    final image = _buildImage();
    if (image == null) {
      return Text(visual.altText ?? 'Зображення недоступне.');
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        child: InkWell(
          onTap: () => _openFullScreen(context),
          child: SizedBox(
            width: double.infinity,
            height: previewHeight,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: image,
                ),
                const Positioned(
                  top: 10,
                  right: 10,
                  child: _ImageOverlayBadge(
                    icon: Icons.fullscreen_rounded,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget? _buildImage() {
    final source = visual.value ?? '';
    Widget image;
    if (visual.hasEmbeddedImage) {
      image = Image.memory(
        visual.bytes!,
        fit: BoxFit.contain,
        errorBuilder: _imageErrorBuilder,
      );
    } else if (source.startsWith('http://') || source.startsWith('https://')) {
      image = Image.network(
        source,
        fit: BoxFit.contain,
        errorBuilder: _imageErrorBuilder,
      );
    } else if (source.startsWith('/') || source.contains(':/')) {
      image = Image.file(
        io.File(source),
        fit: BoxFit.contain,
        errorBuilder: _imageErrorBuilder,
      );
    } else if (source.trim().isNotEmpty) {
      image = Image.asset(
        source,
        fit: BoxFit.contain,
        errorBuilder: _imageErrorBuilder,
      );
    } else {
      return null;
    }
    return image;
  }

  Widget _imageErrorBuilder(
    BuildContext context,
    Object error,
    StackTrace? stackTrace,
  ) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.broken_image_outlined, size: 42, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 8),
            Text(
              visual.altText ?? 'Не вдалося відкрити зображення.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openFullScreen(BuildContext context) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (context) => _FullScreenImagePage(visual: visual),
      ),
    );
  }
}

class _FullScreenImagePage extends StatelessWidget {
  const _FullScreenImagePage({required this.visual});

  final QuestionVisual visual;

  @override
  Widget build(BuildContext context) {
    final image = _ZoomableImage(visual: visual, compact: true)._buildImage();
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: image == null
                  ? Center(
                      child: Text(
                        visual.altText ?? 'Зображення недоступне.',
                        style: const TextStyle(color: Colors.white70),
                      ),
                    )
                  : InteractiveViewer(
                      minScale: 0.5,
                      maxScale: 6,
                      boundaryMargin: const EdgeInsets.all(80),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: image,
                        ),
                      ),
                    ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton.filled(
                tooltip: 'Закрити',
                onPressed: () => Navigator.of(context).pop(),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withOpacity(0.18),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
            const Positioned(
              left: 16,
              right: 72,
              bottom: 14,
              child: Text(
                'Зведіть або розведіть пальці, щоб змінити масштаб',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImageOverlayBadge extends StatelessWidget {
  const _ImageOverlayBadge({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.64),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Icon(icon, size: 18, color: Colors.white),
      ),
    );
  }
}

class _ScrollableVisualTable extends StatefulWidget {
  const _ScrollableVisualTable({required this.visual, required this.compact});

  final QuestionVisual visual;
  final bool compact;

  @override
  State<_ScrollableVisualTable> createState() => _ScrollableVisualTableState();
}

class _ScrollableVisualTableState extends State<_ScrollableVisualTable> {
  final _horizontalController = ScrollController();
  final _verticalController = ScrollController();

  var _showLeft = false;
  var _showRight = false;
  var _showUp = false;
  var _showDown = false;

  @override
  void initState() {
    super.initState();
    _horizontalController.addListener(_updateHints);
    _verticalController.addListener(_updateHints);
    _scheduleHintUpdate();
  }

  @override
  void didUpdateWidget(covariant _ScrollableVisualTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleHintUpdate();
  }

  @override
  void dispose() {
    _horizontalController
      ..removeListener(_updateHints)
      ..dispose();
    _verticalController
      ..removeListener(_updateHints)
      ..dispose();
    super.dispose();
  }

  void _scheduleHintUpdate() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateHints();
    });
  }

  void _updateHints() {
    final h = _horizontalController.hasClients
        ? _horizontalController.position
        : null;
    final v = _verticalController.hasClients ? _verticalController.position : null;

    final showLeft = h != null && h.pixels > h.minScrollExtent + 1;
    final showRight = h != null && h.pixels < h.maxScrollExtent - 1;
    final showUp = v != null && v.pixels > v.minScrollExtent + 1;
    final showDown = v != null && v.pixels < v.maxScrollExtent - 1;

    if (showLeft == _showLeft &&
        showRight == _showRight &&
        showUp == _showUp &&
        showDown == _showDown) {
      return;
    }
    setState(() {
      _showLeft = showLeft;
      _showRight = showRight;
      _showUp = showUp;
      _showDown = showDown;
    });
  }

  Future<void> _scrollBy(ScrollController controller, double delta) async {
    if (!controller.hasClients) return;
    final position = controller.position;
    final target = (position.pixels + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    await controller.animateTo(
      target.toDouble(),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rowWidgets = <TableRow>[];
    if (widget.visual.headers.isNotEmpty) {
      rowWidgets.add(
        TableRow(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
          ),
          children: [
            for (final header in widget.visual.headers)
              _TableCellText(header, header: true),
          ],
        ),
      );
    }
    for (final row in widget.visual.rows) {
      rowWidgets.add(
        TableRow(
          children: [for (final cell in row) _TableCellText(cell)],
        ),
      );
    }

    if (rowWidgets.isEmpty) return const Text('Таблиця порожня.');

    final maxHeight = widget.compact ? 300.0 : 380.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Scrollbar(
              controller: _verticalController,
              thumbVisibility: _showUp || _showDown,
              notificationPredicate: (notification) =>
                  notification.metrics.axis == Axis.vertical,
              child: SingleChildScrollView(
                controller: _verticalController,
                scrollDirection: Axis.vertical,
                child: Scrollbar(
                  controller: _horizontalController,
                  thumbVisibility: _showLeft || _showRight,
                  notificationPredicate: (notification) =>
                      notification.metrics.axis == Axis.horizontal,
                  child: SingleChildScrollView(
                    controller: _horizontalController,
                    scrollDirection: Axis.horizontal,
                    child: Table(
                      border: TableBorder.all(color: Theme.of(context).colorScheme.outlineVariant),
                      defaultColumnWidth: const IntrinsicColumnWidth(),
                      children: rowWidgets,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_showLeft)
            Positioned(
              left: 4,
              top: 0,
              bottom: 0,
              child: Center(
                child: _ScrollHintButton(
                  icon: Icons.chevron_left_rounded,
                  tooltip: 'Прокрутити ліворуч',
                  onTap: () => _scrollBy(_horizontalController, -180),
                ),
              ),
            ),
          if (_showRight)
            Positioned(
              right: 4,
              top: 0,
              bottom: 0,
              child: Center(
                child: _ScrollHintButton(
                  icon: Icons.chevron_right_rounded,
                  tooltip: 'Прокрутити праворуч',
                  onTap: () => _scrollBy(_horizontalController, 180),
                ),
              ),
            ),
          if (_showUp)
            Positioned(
              top: 4,
              left: 0,
              right: 0,
              child: Center(
                child: _ScrollHintButton(
                  icon: Icons.keyboard_arrow_up_rounded,
                  tooltip: 'Прокрутити вгору',
                  onTap: () => _scrollBy(_verticalController, -160),
                ),
              ),
            ),
          if (_showDown)
            Positioned(
              bottom: 4,
              left: 0,
              right: 0,
              child: Center(
                child: _ScrollHintButton(
                  icon: Icons.keyboard_arrow_down_rounded,
                  tooltip: 'Прокрутити вниз',
                  onTap: () => _scrollBy(_verticalController, 160),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ScrollHintButton extends StatelessWidget {
  const _ScrollHintButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Theme.of(context).colorScheme.primary.withOpacity(0.88),
        shape: const CircleBorder(),
        elevation: 3,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Icon(icon, size: 20, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class _TableCellText extends StatelessWidget {
  const _TableCellText(this.text, {this.header = false});

  final String text;
  final bool header;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Text(
        text,
        style: TextStyle(fontWeight: header ? FontWeight.w900 : FontWeight.w500),
      ),
    );
  }
}
