import 'package:flutter/material.dart';

class LoadingSpinner extends StatelessWidget {
  const LoadingSpinner({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(strokeWidth: 2, semanticsLabel: label),
      ),
    ),
  );
}

class LoadingSkeleton extends StatelessWidget {
  const LoadingSkeleton({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    label: label,
    child: ExcludeSemantics(child: child),
  );
}

class SkeletonBlock extends StatelessWidget {
  const SkeletonBlock({super.key, this.width, required this.height});

  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .09),
      borderRadius: BorderRadius.circular(8),
    ),
  );
}

class SkeletonRows extends StatelessWidget {
  const SkeletonRows({
    super.key,
    required this.label,
    this.count = 3,
    this.leadingSize,
    this.lines = 2,
    this.card = true,
  });

  final String label;
  final int count;
  final double? leadingSize;
  final int lines;
  final bool card;

  @override
  Widget build(BuildContext context) => LoadingSkeleton(
    label: label,
    child: Column(
      spacing: 9,
      children: List.generate(count, (index) {
        final row = Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            spacing: 12,
            children: [
              if (leadingSize case final size?)
                SkeletonBlock(width: size, height: size),
              Expanded(
                child: Column(
                  spacing: 6,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var line = 0; line < lines; line++)
                      FractionallySizedBox(
                        widthFactor: line.isEven ? .62 : .39,
                        child: SkeletonBlock(height: line == 0 ? 14 : 10),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
        return card ? Card(margin: EdgeInsets.zero, child: row) : row;
      }),
    ),
  );
}

class FormSkeleton extends StatelessWidget {
  const FormSkeleton({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: LoadingSkeleton(
          label: label,
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: SkeletonBlock(width: 150, height: 20),
              ),
              SkeletonBlock(height: 52),
              SkeletonBlock(height: 52),
              SkeletonBlock(height: 52),
              SkeletonBlock(height: 52),
            ],
          ),
        ),
      ),
    ),
  );
}
