import 'package:material_ui/material_ui.dart';

import '../library.dart';
import '../poster_shelf.dart';
import 'screen_store.dart';

class ScreenShelf extends StatelessWidget {
  const ScreenShelf({
    super.key,
    required this.entries,
    required this.details,
    required this.mobile,
    required this.onEdit,
  });
  final List<Entry> entries;
  final Map<int, ScreenInfo> details;
  final bool mobile;
  final void Function(BuildContext anchor, [Entry? entry, Medium? medium])
  onEdit;

  @override
  Widget build(BuildContext context) => PosterShelf(
    entries: entries,
    medium: Medium.screen,
    mobile: mobile,
    onEdit: onEdit,
    statuses: [for (final s in WatchStatus.values) s.label],
    status: (id) => details[id]?.status?.label,
    caption: (id) => details[id]?.caption ?? '',
  );
}
