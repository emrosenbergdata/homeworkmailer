import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../services/services.dart';
import '../../services/storage_space.dart';

/// A red note when the phone is nearly full; nothing otherwise.
class LowStorageWarning extends StatefulWidget {
  const LowStorageWarning({super.key, this.padding = EdgeInsets.zero});

  final EdgeInsetsGeometry padding;

  @override
  State<LowStorageWarning> createState() => _LowStorageWarningState();
}

class _LowStorageWarningState extends State<LowStorageWarning> {
  late final Future<StorageSpace?> _space = context
      .read<Services>()
      .storageSpace();

  @override
  Widget build(BuildContext context) => FutureBuilder<StorageSpace?>(
    future: _space,
    builder: (context, snapshot) {
      if (snapshot.data?.isLow != true) return const SizedBox.shrink();
      return Padding(
        padding: widget.padding,
        child: Text(
          'Your phone is almost full. $lowStorageAdvice To remove '
          'homework photos, go to Settings → Photo Storage.',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      );
    },
  );
}
