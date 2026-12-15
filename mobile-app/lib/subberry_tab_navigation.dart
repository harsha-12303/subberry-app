import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'portal_theme.dart';

@immutable
class SubberryNavigationTab {
  const SubberryNavigationTab({
    required this.id,
    required this.label,
    required this.icon,
    required this.page,
  });

  final String id;
  final String label;
  final IconData icon;
  final Widget page;
}

class SubberryTabNavigation extends StatefulWidget {
  const SubberryTabNavigation({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onSelected,
    this.overlayPage,
    this.extendBody = false,
    this.wrapLabels = false,
    this.indicatorColor = portalAccentTint,
    this.selectedColor,
  }) : assert(tabs.length > 0),
       assert(selectedIndex >= 0 && selectedIndex < tabs.length);

  final List<SubberryNavigationTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget? overlayPage;

  /// Lets tab content scroll underneath the floating bar.
  /// Scrollable pages reserve [bottomClearanceOf] in their content padding.
  final bool extendBody;
  final bool wrapLabels;
  final Color indicatorColor;
  final Color? selectedColor;

  static double bottomClearanceOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TabBarClearance>()?.bottom ??
      0;

  @override
  State<SubberryTabNavigation> createState() => _SubberryTabNavigationState();
}

class _SubberryTabNavigationState extends State<SubberryTabNavigation> {
  late final PageController _controller = PageController(
    initialPage: widget.selectedIndex,
  );
  late int _visibleIndex = widget.selectedIndex;

  @override
  void didUpdateWidget(covariant SubberryTabNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.overlayPage == null &&
        widget.selectedIndex != oldWidget.selectedIndex &&
        widget.selectedIndex != _visibleIndex) {
      _controller.animateToPage(
        widget.selectedIndex,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handlePageChanged(int index) {
    if (index == _visibleIndex) return;
    setState(() => _visibleIndex = index);
    widget.onSelected(index);
  }

  void _handleTabTap(int index) {
    widget.onSelected(index);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final labelGrowth = widget.wrapLabels
        ? (MediaQuery.textScalerOf(context).scale(22) - 22)
              .clamp(0.0, double.infinity)
              .toDouble()
        : 0.0;
    final barHeight = 64.0 + labelGrowth;
    final bottomClearance = barHeight + 12 + bottomInset + 12;
    final horizontalInset = widget.wrapLabels ? 12.0 : 20.0;
    final selectedIndex = widget.overlayPage == null
        ? _visibleIndex
        : widget.selectedIndex;

    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: widget.overlayPage != null,
          child: PageView(
            key: const ValueKey('subberry-page-view'),
            controller: _controller,
            physics: const BouncingScrollPhysics(),
            onPageChanged: _handlePageChanged,
            children: [
              for (final tab in widget.tabs)
                _RetainedTabPage(
                  key: PageStorageKey<String>(tab.id),
                  bottomClearance: bottomClearance,
                  extendBody: widget.extendBody,
                  child: tab.page,
                ),
            ],
          ),
        ),
        if (widget.overlayPage case final overlay?)
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.only(bottom: bottomClearance),
              child: overlay,
            ),
          ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              horizontalInset,
              0,
              horizontalInset,
              12 + bottomInset,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: widget.wrapLabels ? 460 : 420,
              ),
              child: SizedBox(
                height: barHeight,
                width: double.infinity,
                child: _GlassTabBar(
                  tabs: widget.tabs,
                  selectedIndex: selectedIndex,
                  onSelected: _handleTabTap,
                  wrapLabels: widget.wrapLabels,
                  indicatorColor: widget.indicatorColor,
                  selectedColor:
                      widget.selectedColor ??
                      (widget.wrapLabels
                          ? Theme.of(context).colorScheme.primary
                          : portalGreenDark),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TabBarClearance extends InheritedWidget {
  const _TabBarClearance({required this.bottom, required super.child});

  final double bottom;

  @override
  bool updateShouldNotify(_TabBarClearance oldWidget) =>
      bottom != oldWidget.bottom;
}

class _RetainedTabPage extends StatefulWidget {
  const _RetainedTabPage({
    super.key,
    required this.child,
    required this.bottomClearance,
    required this.extendBody,
  });

  final Widget child;
  final double bottomClearance;
  final bool extendBody;

  @override
  State<_RetainedTabPage> createState() => _RetainedTabPageState();
}

class _RetainedTabPageState extends State<_RetainedTabPage>
    with AutomaticKeepAliveClientMixin<_RetainedTabPage> {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (widget.extendBody) {
      return _TabBarClearance(
        bottom: widget.bottomClearance,
        child: widget.child,
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: widget.bottomClearance),
      child: widget.child,
    );
  }
}

class _GlassTabBar extends StatefulWidget {
  const _GlassTabBar({
    required this.tabs,
    required this.selectedIndex,
    required this.onSelected,
    required this.wrapLabels,
    required this.indicatorColor,
    required this.selectedColor,
  });

  final List<SubberryNavigationTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool wrapLabels;
  final Color indicatorColor;
  final Color selectedColor;

  @override
  State<_GlassTabBar> createState() => _GlassTabBarState();
}

class _GlassTabBarState extends State<_GlassTabBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _position = AnimationController.unbounded(
    vsync: this,
    value: widget.selectedIndex.toDouble(),
  );
  bool _dragging = false;

  @override
  void didUpdateWidget(covariant _GlassTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging && widget.selectedIndex != oldWidget.selectedIndex) {
      _settle(widget.selectedIndex);
    }
  }

  void _settle(int index, {double velocity = 0}) {
    _position.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 420, damping: 28),
        _position.value,
        index.toDouble(),
        velocity,
      ),
    );
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(44),
      boxShadow: [
        BoxShadow(
          color: portalInk.withValues(alpha: .14),
          blurRadius: 24,
          offset: const Offset(0, 9),
        ),
        BoxShadow(
          color: Colors.white.withValues(alpha: .35),
          blurRadius: 3,
          offset: const Offset(0, -1),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(44),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white.withValues(alpha: .70),
                Color.lerp(
                  Colors.white,
                  widget.indicatorColor,
                  .10,
                )!.withValues(alpha: .48),
              ],
            ),
            borderRadius: BorderRadius.circular(44),
            border: Border.all(color: Colors.white.withValues(alpha: .75)),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final itemWidth = constraints.maxWidth / widget.tabs.length;
              final rtl = Directionality.of(context) == TextDirection.rtl;
              double indexAt(double x) {
                final visualIndex = (x / itemWidth).clamp(
                  0.0,
                  widget.tabs.length - 1.0,
                );
                return rtl ? widget.tabs.length - 1 - visualIndex : visualIndex;
              }

              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragStart: (details) {
                  _dragging = true;
                  _position.stop();
                  _position.value = indexAt(
                    details.localPosition.dx - itemWidth / 2,
                  );
                },
                onHorizontalDragUpdate: (details) {
                  _position.value = indexAt(
                    details.localPosition.dx - itemWidth / 2,
                  );
                },
                onHorizontalDragEnd: (details) {
                  _dragging = false;
                  final index = _position.value.round().clamp(
                    0,
                    widget.tabs.length - 1,
                  );
                  _settle(
                    index,
                    velocity:
                        (rtl ? -1 : 1) *
                        details.velocity.pixelsPerSecond.dx /
                        itemWidth,
                  );
                  widget.onSelected(index);
                },
                onHorizontalDragCancel: () {
                  _dragging = false;
                  _settle(widget.selectedIndex);
                },
                child: Stack(
                  children: [
                    AnimatedBuilder(
                      animation: _position,
                      builder: (context, child) {
                        final logical = _position.value.clamp(
                          0.0,
                          widget.tabs.length - 1.0,
                        );
                        final visual = rtl
                            ? widget.tabs.length - 1 - logical
                            : logical;
                        return Positioned(
                          left: itemWidth * visual + (itemWidth - 48) / 2,
                          top: 7,
                          width: 48,
                          height: 36,
                          child: child!,
                        );
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Color.lerp(
                                Colors.white,
                                widget.indicatorColor,
                                .58,
                              )!.withValues(alpha: .85),
                              widget.indicatorColor.withValues(alpha: .60),
                            ],
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: .8),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: portalInk.withValues(alpha: .13),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (var index = 0; index < widget.tabs.length; index++)
                          Expanded(
                            child: _GlassTabButton(
                              tab: widget.tabs[index],
                              selected: index == widget.selectedIndex,
                              onTap: () => widget.onSelected(index),
                              wrapLabel: widget.wrapLabels,
                              foregroundColor: index == widget.selectedIndex
                                  ? widget.selectedColor
                                  : portalMuted,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
}

class _GlassTabButton extends StatelessWidget {
  const _GlassTabButton({
    required this.tab,
    required this.selected,
    required this.onTap,
    required this.wrapLabel,
    required this.foregroundColor,
  });

  final SubberryNavigationTab tab;
  final bool selected;
  final VoidCallback onTap;
  final bool wrapLabel;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) => Semantics(
    key: ValueKey('subberry-tab-${tab.id}'),
    button: true,
    selected: selected,
    label: tab.label,
    onTap: onTap,
    child: ExcludeSemantics(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(44),
          child: SizedBox.expand(
            child: Column(
              mainAxisAlignment: wrapLabel
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.center,
              children: [
                if (wrapLabel) const SizedBox(height: 10),
                SizedBox(
                  width: 44,
                  height: 30,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: Icon(
                        tab.icon,
                        key: ValueKey(selected),
                        size: 21,
                        color: foregroundColor,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 180),
                  style: TextStyle(
                    color: foregroundColor,
                    fontFamily: wrapLabel ? 'Inter' : null,
                    fontSize: 10,
                    height: 1.1,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: wrapLabel ? 2 : 0,
                    ),
                    child: Text(
                      tab.label,
                      maxLines: wrapLabel ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
