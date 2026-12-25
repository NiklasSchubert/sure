import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';
import '../widgets/sure_card.dart';
import 'sync_status.dart';

/// The page of a form. It has a normal app bar, as a large header would take the
/// room above the keyboard. Put the `Form` around it.
class FormPage extends StatelessWidget {
  final String title;

  /// While it saves, so that nothing opens on top of the form.
  final bool isLocked;
  final List<Widget> children;
  final Widget saveBar;

  const FormPage({
    super.key,
    required this.title,
    required this.isLocked,
    required this.children,
    required this.saveBar,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: SyncStatusTitle(title: title)),
      body: SafeArea(
        child: FormBody(
          saveBar: saveBar,
          child: AbsorbPointer(
            absorbing: isLocked,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

/// The fields of a form, all of them mounted, above a [saveBar] that stays in
/// view. Where the keyboard leaves too little room, the bar follows the fields.
class FormBody extends StatefulWidget {
  final Widget child;
  final Widget saveBar;

  const FormBody({super.key, required this.child, required this.saveBar});

  @override
  State<FormBody> createState() => _FormBodyState();
}

class _FormBodyState extends State<FormBody> {
  // With text of the normal size
  static const _minHeightWithSaveBar = 240.0;
  static const _minHeightOfFields = 96.0;

  /// The field to look at until the user touches the form.
  BuildContext? _problem;
  double _shownHeight = 0;

  void _showProblem(BuildContext field) {
    _problem = field;
    WidgetsBinding.instance.addPostFrameCallback((_) => _keepProblemInView());
  }

  void _keepProblemInView() {
    final problem = _problem;
    if (problem != null && problem.mounted) _reveal(problem);
  }

  // The keyboard, an error in the save bar and extras that open all move the
  // fields without asking what the user looks at
  bool _onMetricsChanged(ScrollMetricsNotification notification) {
    if (notification.depth != 0) return false;
    final height = notification.metrics.viewportDimension;
    final hasShrunk = height < _shownHeight;
    _shownHeight = height;

    if (_problem != null) {
      _keepProblemInView();
    } else if (hasShrunk) {
      _keepFocusInView();
    }
    return false;
  }

  void _keepFocusInView() {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null || focused.findAncestorStateOfType<_FormBodyState>() != this) return;
    _reveal(_fieldAround(focused));
  }

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    return Listener(
      onPointerDown: (_) => _problem = null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final height = constraints.maxHeight;
          final hasRoomForSaveBar = height >= textScaler.scale(_minHeightWithSaveBar);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: NotificationListener<ScrollMetricsNotification>(
                  onNotification: _onMetricsChanged,
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(SureSpacing.xl),
                          child: widget.child,
                        ),
                        if (!hasRoomForSaveBar) widget.saveBar,
                      ],
                    ),
                  ),
                ),
              ),
              if (hasRoomForSaveBar)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: height - textScaler.scale(_minHeightOfFields),
                  ),
                  // From its end, where the button is
                  child: SingleChildScrollView(
                    reverse: true,
                    primary: false,
                    child: widget.saveBar,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The box around the text that has the focus.
BuildContext _fieldAround(BuildContext focused) {
  var field = focused;
  focused.visitAncestorElements((ancestor) {
    if (ancestor.widget is! InputDecorator) return true;
    field = ancestor;
    return false;
  });
  return field;
}

/// Fields few people need, below a row that opens them. They keep what was
/// entered while they are closed.
class FormExtras extends StatefulWidget {
  final String title;
  final List<Widget> children;

  const FormExtras({super.key, required this.title, required this.children});

  @override
  State<FormExtras> createState() => _FormExtrasState();
}

class _FormExtrasState extends State<FormExtras> {
  final _expansion = ExpansibleController();

  @override
  void dispose() {
    _expansion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SureCard(
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        controller: _expansion,
        title: Text(widget.title),
        shape: const Border(),
        maintainState: true,
        childrenPadding: const EdgeInsets.fromLTRB(
          SureSpacing.xl,
          SureSpacing.md,
          SureSpacing.xl,
          SureSpacing.xl,
        ),
        children: widget.children,
      ),
    );
  }
}

/// Whether all fields of [form] are valid. If not, the first that is not comes
/// into view, as the button that saves can be pressed from anywhere.
bool validateInView(GlobalKey<FormState> form) {
  final firstInvalid = form.currentState?.validateGranularly().firstOrNull;
  if (firstInvalid == null) return true;
  scrollToProblem(firstInvalid.context);
  return false;
}

/// For a form without a `Form`: brings the first field that has an error into
/// view. [errors] are in the order of the page.
void scrollToFirstError(Map<GlobalKey, String?> errors) {
  final firstInvalid = errors.entries.where((entry) => entry.value != null).firstOrNull;
  final field = firstInvalid?.key.currentContext;
  if (field != null) scrollToProblem(field);
}

/// Brings [field] into view together with the problem it is about to show. Opens the
/// [FormExtras] around it. In a [FormBody] it stays in view when the keyboard opens.
void scrollToProblem(BuildContext field) {
  field.findAncestorStateOfType<_FormExtrasState>()?._expansion.expand();
  final body = field.findAncestorStateOfType<_FormBodyState>();
  if (body != null) return body._showProblem(field);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (field.mounted) _reveal(field);
  });
}

void _reveal(BuildContext field) {
  for (final edge in [
    ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    ScrollPositionAlignmentPolicy.keepVisibleAtStart,
  ]) {
    Scrollable.ensureVisible(field, alignmentPolicy: edge);
  }
}
