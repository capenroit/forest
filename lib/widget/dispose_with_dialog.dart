import 'package:flutter/widgets.dart';

/// Wraps a dialog builder so [onDispose] runs only when the dialog is removed
/// from the widget tree.
///
/// Don't dispose a dialog's TextEditingControllers right after
/// `await showDialog(...)`: that future completes as soon as the dialog is
/// popped, while its text fields are still on screen for the closing animation.
WidgetBuilder disposeWithDialog(VoidCallback onDispose, WidgetBuilder builder) {
  return (context) => _DisposeOnUnmount(
        onDispose: onDispose,
        child: Builder(builder: builder),
      );
}

class _DisposeOnUnmount extends StatefulWidget {
  const _DisposeOnUnmount({required this.onDispose, required this.child});

  final VoidCallback onDispose;
  final Widget child;

  @override
  State<_DisposeOnUnmount> createState() => _DisposeOnUnmountState();
}

class _DisposeOnUnmountState extends State<_DisposeOnUnmount> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
