import 'package:material_ui/material_ui.dart';

import '../models.dart';
import 'common.dart';

/// Asks for the note on a dose. Returns null when dismissed, and an empty text
/// when the note was cleared.
Future<String?> askNote(BuildContext context, DoseLog log) =>
    showSheet(context, (_) => _NoteSheet(log));

/// Opens the note of an as-needed dose, which has no sheet of its own.
class NoteButton extends StatelessWidget {
  const NoteButton(this.log, {super.key});
  final DoseLog log;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return IconButton(
      tooltip:
          '${log.note.isEmpty ? 'Add a' : 'Change the'} note for ${log.name}',
      icon: const Icon(Icons.edit_note),
      onPressed: () async {
        final note = await askNote(context, log);
        if (note != null) await store.setNote(log, note);
      },
    );
  }
}

class _NoteSheet extends StatefulWidget {
  const _NoteSheet(this.log);
  final DoseLog log;
  @override
  State<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<_NoteSheet> {
  late final _text = TextEditingController(text: widget.log.note);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() =>
      Navigator.pop(context, _text.text.replaceAll(RegExp(r'\s+'), ' ').trim());

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Note for ${widget.log.name}',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _text,
          autofocus: true,
          minLines: 1,
          maxLines: 3,
          // Notes share the one small record with everything else.
          maxLength: 200,
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Note',
            hintText: 'Felt dizzy',
          ),
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 12),
        FilledButton(onPressed: _save, child: const Text('Save note')),
      ],
    ),
  );
}
