// Covers a canvas that another window opened or deleted.
// Used by Workspace, which shows it as a dialog for as long as the canvas is gone.

import 'package:elseplane/library/library_controller.dart';
import 'package:elseplane/ui/common/inline_status.dart';
import 'package:elseplane/ui/common/surface_dialog.dart';
import 'package:material_ui/material_ui.dart';

class CanvasCover extends StatefulWidget {
  const CanvasCover({required this.library, required this.onChooseCanvas, super.key});

  final LibraryController library;
  final VoidCallback onChooseCanvas;

  @override
  State<CanvasCover> createState() => _CanvasCoverState();
}

class _CanvasCoverState extends State<CanvasCover> {
  var _failed = false;

  Future<void> _useHere() async {
    setState(() => _failed = false);
    try {
      await widget.library.openCanvas(widget.library.openId);
    } on Object catch (error) {
      debugPrint('Could not take the canvas back: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: false,
    child: ListenableBuilder(
      listenable: widget.library,
      builder: (context, _) {
        final deleted = widget.library.state == OpenCanvasState.deleted;
        return SurfaceConfirmationDialog(
          focusesContent: true,
          title: Text('This canvas was ${deleted ? 'deleted' : 'opened'} in another window.'),
          content: _failed && !deleted ? const InlineStatus('Could not open canvas. Please try again.') : null,
          actions: [
            if (deleted)
              FilledButton(autofocus: true, onPressed: widget.onChooseCanvas, child: const Text('Choose canvas'))
            else ...[
              OutlinedButton(onPressed: widget.onChooseCanvas, child: const Text('Choose canvas')),
              FilledButton(autofocus: true, onPressed: _useHere, child: const Text('Use here')),
            ],
          ],
        );
      },
    ),
  );
}
