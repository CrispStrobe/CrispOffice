import 'dart:convert';

import 'package:quds_office_engine/quds_office_automation.dart';

import 'contract.dart';
import 'operation_schemas.dart';
import 'operation_schemas_review.dart';

Map<String, Object?>? _schemas;

/// The JSON Schemas of every operation, by format and operation name.
Map<String, Object?> get _allSchemas => _schemas ??= () {
  final all = jsonDecode(operationSchemaJson) as Map<String, Object?>;
  (all['docx']! as Map<String, Object?>).addAll(reviewOperationSchemas);
  return all;
}();

/// The schema entry `{description, params}` of [operation] in [format].
///
/// An operation the table does not describe yet still gets its parameter
/// names from the engine, so a newer engine never hides an operation.
Map<String, Object?> operationSchema(
  OfficeMacroFormat format,
  String operation,
) {
  final known = (_allSchemas[format.name] as Map<String, Object?>?)?[operation];
  if (known is Map<String, Object?>) return known;
  final fields = OfficeOperationCatalog.fields(format)[operation] ?? const [];
  return {
    'description': 'Apply $operation (no detailed schema yet).',
    'params': {
      'type': 'object',
      'additionalProperties': false,
      'properties': {for (final field in fields) field: <String, Object?>{}},
      'required': const <String>[],
    },
  };
}

/// `operations`: the edit operations of one format, or of all, with a JSON
/// Schema for the arguments of each.
DocOutcome docOperations({String? format, bool namesOnly = false}) {
  final formats = format == null
      ? OfficeMacroFormat.values
      : [
          OfficeMacroFormat.values.firstWhere(
            (value) => value.name == format,
            orElse: () => throw DocException(
              DocErrorCode.usage,
              '--format must be docx, xlsx or pptx, not "$format".',
            ),
          ),
        ];
  return DocOutcome({
    for (final value in formats)
      value.name: namesOnly
          ? (OfficeOperationCatalog.fields(value).keys.toList()..sort())
          : {
              for (final operation in OfficeOperationCatalog.fields(
                value,
              ).keys.toList()..sort())
                operation: operationSchema(value, operation),
            },
  });
}
