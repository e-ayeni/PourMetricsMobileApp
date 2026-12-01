import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/dio_provider.dart';

class StaffPermissionEditor extends ConsumerStatefulWidget {
  const StaffPermissionEditor({super.key, required this.userId});
  final String userId;
  @override
  ConsumerState<StaffPermissionEditor> createState() =>
      _StaffPermissionEditorState();
}

class _StaffPermissionEditorState extends ConsumerState<StaffPermissionEditor> {
  List<dynamic>? catalogue;
  Set<String> selected = {};
  int version = 0;
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final dio = ref.read(dioProvider);
      final values = await Future.wait([
        dio.get('/users/permission-catalogue'),
        dio.get('/users/${widget.userId}/permissions'),
      ]);
      if (!mounted) return;
      setState(() {
        catalogue = values[0].data as List;
        final data = values[1].data as Map;
        selected = Set<String>.from(data['permissions'] as List);
        version = data['version'] as int;
      });
    } catch (_) {
      if (mounted)
        setState(() => error = 'Could not load permissions. Close and retry.');
    }
  }

  Future<void> _save(bool defaults) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(dioProvider)
          .put(
            '/users/${widget.userId}/permissions',
            data: {
              'expectedVersion': version,
              'permissions': defaults ? null : selected.toList(),
            },
          );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted)
        setState(
          () => error =
              'Could not save. Access may have changed; close and reload.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Staff permissions'),
    content: SizedBox(
      width: 500,
      child: catalogue == null
          ? Text(error ?? 'Loading permissions…')
          : ListView(
              shrinkWrap: true,
              children: [
                const Text(
                  'Applies across the business. Venue receiving restrictions still apply. Changes are audited. Changing the role restores its defaults.',
                ),
                ...catalogue!.map(
                  (p) => CheckboxListTile(
                    title: Text(p['name'] as String),
                    subtitle: Text(p['description'] as String),
                    value: selected.contains(p['code']),
                    onChanged: busy
                        ? null
                        : (v) => setState(() {
                            v == true
                                ? selected.add(p['code'] as String)
                                : selected.remove(p['code']);
                          }),
                  ),
                ),
                if (error != null) Text(error!),
              ],
            ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Close'),
      ),
      TextButton(
        onPressed: busy || catalogue == null ? null : () => _save(true),
        child: const Text('Role defaults'),
      ),
      FilledButton(
        onPressed: busy || catalogue == null ? null : () => _save(false),
        child: const Text('Save'),
      ),
    ],
  );
}
