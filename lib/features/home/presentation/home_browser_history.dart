import 'package:flutter/widgets.dart';

/// Registers before MaterialApp so tab history is handled before Navigator
/// interprets the entry as a request to push a named route.
class HomeBrowserHistory extends StatefulWidget {
  const HomeBrowserHistory({super.key, required this.child});

  final Widget child;

  static HomeBrowserHistoryState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_HomeHistoryScope>()?.history;

  @override
  State<HomeBrowserHistory> createState() => HomeBrowserHistoryState();
}

class HomeBrowserHistoryState extends State<HomeBrowserHistory>
    with WidgetsBindingObserver {
  Future<bool> Function(RouteInformation)? onTabHistory;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Future<bool> didPushRouteInformation(
    RouteInformation routeInformation,
  ) async => await onTabHistory?.call(routeInformation) ?? false;

  @override
  Widget build(BuildContext context) =>
      _HomeHistoryScope(history: this, child: widget.child);
}

class _HomeHistoryScope extends InheritedWidget {
  const _HomeHistoryScope({required this.history, required super.child});

  final HomeBrowserHistoryState history;

  @override
  bool updateShouldNotify(_HomeHistoryScope oldWidget) =>
      oldWidget.history != history;
}
