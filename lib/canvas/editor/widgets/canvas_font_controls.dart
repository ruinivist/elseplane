import 'package:elseplane/canvas/document/canvas_document.dart';
import 'package:elseplane/canvas/editor/editor_session.dart';
import 'package:elseplane/theme/fonts.dart';
import 'package:elseplane/ui/common/notifications.dart';
import 'package:elseplane/ui/common/select.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final List<SelectOption<double>> _fontSizes = [
  for (final size in canvasFontSizes) SelectOption(value: size, label: size.toInt().toString()),
];

class CanvasFontSizeSelect extends StatelessWidget {
  const CanvasFontSizeSelect({required this.value, required this.onChanged, super.key});

  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Select<double>(value: value, options: _fontSizes, onChanged: onChanged);
}

final List<SelectOption<String>> _fontOptions = [
  for (final family in textNodeFontFamilies) SelectOption(value: family, label: family),
];

/// Picks a font for the active element and applies it once it has loaded.
/// Mount one per element: a request belongs to the element it was made for.
class CanvasFontSelect extends StatefulWidget {
  const CanvasFontSelect({
    required this.family,
    required this.readFamily,
    required this.onLoaded,
    this.onChosen,
    this.selectKey,
    this.loadFont = loadTextFont,
    super.key,
  });

  final String family;

  /// Reads the live family, or null when the element can no longer be edited here.
  final String? Function() readFamily;
  final ValueChanged<String> onLoaded;
  final VoidCallback? onChosen;
  final Key? selectKey;
  final Future<void> Function(String) loadFont;

  @override
  State<CanvasFontSelect> createState() => _CanvasFontSelectState();
}

typedef _FontRequest = ({Object token, EditorSession session, String family, int restoration});

class _CanvasFontSelectState extends State<CanvasFontSelect> {
  _FontRequest? _request;

  bool _stillEligible(_FontRequest request) =>
      identical(request.session, context.read<EditorSession>()) &&
      request.session.restorationGeneration == request.restoration &&
      widget.readFamily() == request.family;

  // Checked on every change: a request that was ineligible once must stay canceled.
  void _sessionChanged() {
    if (!_stillEligible(_request!)) setState(_endRequest);
  }

  void _endRequest() {
    _request?.session.removeListener(_sessionChanged);
    _request = null;
  }

  @override
  void dispose() {
    _endRequest();
    super.dispose();
  }

  Future<void> _choose(String family) async {
    final previous = widget.readFamily();
    if (_request != null || previous == null) return;
    widget.onChosen?.call();
    if (family == previous) return;
    final session = context.read<EditorSession>();
    final request = (
      token: Object(),
      session: session,
      family: previous,
      restoration: session.restorationGeneration,
    );
    session.addListener(_sessionChanged);
    setState(() => _request = request);
    var loaded = true;
    try {
      await widget.loadFont(family);
    } on Object {
      loaded = false;
    }
    if (!mounted || !identical(_request?.token, request.token)) return;
    final eligible = _stillEligible(request);
    setState(_endRequest);
    if (!eligible) return;
    if (loaded) {
      widget.onLoaded(family);
    } else {
      context.read<NotificationController>().showError('Could not load font');
    }
  }

  @override
  Widget build(BuildContext context) {
    final family = widget.family;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SearchableSelect<String>(
          key: widget.selectKey,
          value: family,
          options: textNodeFontFamilies.contains(family)
              ? _fontOptions
              : [SelectOption(value: family, label: family), ..._fontOptions],
          preferredValues: [family, defaultFontFamily],
          searchHint: 'Search fonts',
          onChanged: _request == null ? _choose : null,
        ),
        if (_request != null) const Padding(padding: EdgeInsets.only(top: 6), child: LinearProgressIndicator()),
      ],
    );
  }
}
