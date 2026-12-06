import 'dart:async';

final _disableKeychainPrompts = Object();

/// Passive operations can use existing authorizations without requesting UI.
bool get studioKeychainPromptsAllowed =>
    Zone.current[_disableKeychainPrompts] != true;

Future<T> withoutStudioKeychainPrompt<T>(Future<T> Function() action) =>
    runZoned(action, zoneValues: {_disableKeychainPrompts: true});
