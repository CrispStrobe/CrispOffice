import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:quds_office_editor/quds_office_editor.dart'
    show OfficeContextAction, OfficeContextMenu;

import 'studio_desktop_menu.dart';

/// Opens the navigation menu for a page thumbnail or bookmark.
///
/// The returned overlay can be dismissed when its document or pane closes.
/// A copied page location is a PDF fragment such as `#page=3`, suitable for
/// appending to the URL of the same PDF.
OverlayEntry? showStudioPdfNavigationMenu({
  required BuildContext context,
  required Offset globalPosition,
  required String Function(String, String, String) t,
  int? pageIndex,
  String? pageLabel,
  VoidCallback? onGoTo,
  bool bookmark = false,
  String? bookmarkTitle,
  String? bookmarkLocation,
  bool branchExpanded = false,
  VoidCallback? onToggleBranch,
  List<StudioMenuAction> editActions = const [],
  VoidCallback? onDismiss,
}) {
  final pageNumber = pageIndex == null ? null : '${pageIndex + 1}';
  final hasCustomLabel =
      pageLabel != null && pageLabel.isNotEmpty && pageLabel != pageNumber;
  final hasTitle = bookmarkTitle?.trim().isNotEmpty ?? false;
  return OfficeContextMenu.show(
    context: context,
    globalPosition: globalPosition,
    enableFiltering: false,
    keyboardNavigation: true,
    onDismiss: onDismiss,
    actions: [
      if (onGoTo != null)
        OfficeContextAction(
          id: 'goTo',
          label: bookmark
              ? t(
                  'Go to bookmark',
                  'Zum Lesezeichen gehen',
                  'الانتقال إلى الإشارة المرجعية',
                )
              : t('Go to page', 'Zur Seite gehen', 'الانتقال إلى الصفحة'),
          icon: Icons.arrow_forward,
        ),
      if (onToggleBranch != null)
        OfficeContextAction(
          id: 'toggleBranch',
          label: branchExpanded
              ? t('Collapse branch', 'Zweig einklappen', 'طي الفرع')
              : t('Expand branch', 'Zweig ausklappen', 'توسيع الفرع'),
          icon: branchExpanded ? Icons.expand_less : Icons.expand_more,
        ),
      if (hasTitle)
        OfficeContextAction(
          id: 'copyBookmarkTitle',
          label: t(
            'Copy bookmark title',
            'Lesezeichentitel kopieren',
            'نسخ عنوان الإشارة المرجعية',
          ),
          icon: Icons.content_copy,
          separatorBefore: onGoTo != null || onToggleBranch != null,
        ),
      if (pageNumber != null) ...[
        OfficeContextAction(
          id: 'copyNumber',
          label: t('Copy page number', 'Seitenzahl kopieren', 'نسخ رقم الصفحة'),
          icon: Icons.content_copy,
          separatorBefore:
              !hasTitle && (onGoTo != null || onToggleBranch != null),
        ),
        if (hasCustomLabel)
          OfficeContextAction(
            id: 'copyLabel',
            label: t(
              'Copy page label',
              'Seitenbezeichnung kopieren',
              'نسخ تسمية الصفحة',
            ),
            icon: Icons.content_copy,
          ),
        OfficeContextAction(
          id: 'copyLocation',
          label: t(
            'Copy page location',
            'Seitenposition kopieren',
            'نسخ موضع الصفحة',
          ),
          icon: Icons.link,
        ),
      ],
      if (bookmarkLocation != null)
        OfficeContextAction(
          id: 'copyBookmarkLocation',
          label: t(
            'Copy bookmark location',
            'Lesezeichenposition kopieren',
            'نسخ موضع الإشارة المرجعية',
          ),
          icon: Icons.link,
        ),
      for (var index = 0; index < editActions.length; index++)
        OfficeContextAction(
          id: 'pdf-edit-${editActions[index].id}',
          label: editActions[index].label,
          icon: editActions[index].icon,
          enabled: editActions[index].onSelected != null,
          separatorBefore:
              index == 0 &&
              (pageNumber != null ||
                  hasTitle ||
                  onGoTo != null ||
                  onToggleBranch != null),
        ),
    ],
    onSelect: (id) async {
      if (!context.mounted) return;
      switch (id) {
        case 'goTo':
          onGoTo?.call();
        case 'toggleBranch':
          onToggleBranch?.call();
        case 'copyBookmarkTitle' when bookmarkTitle != null:
          await Clipboard.setData(ClipboardData(text: bookmarkTitle));
        case 'copyBookmarkLocation' when bookmarkLocation != null:
          await Clipboard.setData(ClipboardData(text: bookmarkLocation));
        case 'copyNumber' when pageNumber != null:
          await Clipboard.setData(ClipboardData(text: pageNumber));
        case 'copyLabel' when pageLabel != null:
          await Clipboard.setData(ClipboardData(text: pageLabel));
        case 'copyLocation' when pageNumber != null:
          await Clipboard.setData(ClipboardData(text: '#page=$pageNumber'));
        default:
          for (final action in editActions) {
            if (id == 'pdf-edit-${action.id}') {
              action.onSelected?.call();
              return;
            }
          }
      }
    },
  );
}
