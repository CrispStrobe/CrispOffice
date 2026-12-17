import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Keeps outside clicks from closing an editor or credential form while
/// allowing Escape to request cancellation through the form's PopScope.
Future<T?> showStudioKeyboardDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = false,
}) => showDialog<T>(
  context: context,
  barrierDismissible: barrierDismissible,
  builder: (context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () {
        unawaited(Navigator.of(context).maybePop());
      },
    },
    child: FocusScope(autofocus: true, child: Builder(builder: builder)),
  ),
);
