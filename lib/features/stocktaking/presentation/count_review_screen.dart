import 'package:flutter/material.dart';
import '../../../core/ui/ui.dart';
import '../domain/count_models.dart';

/// Review before finalising: differences first, worst first, matches
/// collapsed. Pops with an entry id when staff tap a product to recount it,
/// or `true` once finalised.
class CountReviewScreen extends StatefulWidget {
  const CountReviewScreen({
    super.key,
    required this.session,
    required this.canFinalise,
    required this.onFinalise,
    this.areaName,
    this.cannotFinaliseReason,
  });

  final CountSession session;
  final bool canFinalise;
  final String? cannotFinaliseReason;
  final Future<bool> Function() onFinalise;
  final String? areaName;

  @override
  State<CountReviewScreen> createState() => _CountReviewScreenState();
}

class _CountReviewScreenState extends State<CountReviewScreen> {
  bool _showMatches = false;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final c = context.pm;
    final entries = widget.session.entries;
    final differ = entries.where((e) => e.needsCheck).toList()
      ..sort((a, b) => b.differenceWeight.compareTo(a.differenceWeight));
    final match = entries.where((e) => e.isCounted && !e.needsCheck).toList();
    final stage = StatusWords.stage(widget.session.stage);

    return Scaffold(
      appBar: AppBar(title: Text('Review ${stage.toLowerCase()}')),
      body: ListView(
        padding:
            const EdgeInsets.fromLTRB(PmSpace.s4, 0, PmSpace.s4, PmSpace.s6),
        children: [
          PmHero(
            overline: widget.areaName,
            stats: [
              PmHeroStat('${entries.length}', 'counted'),
              PmHeroStat('${match.length}', 'match'),
              PmHeroStat('${differ.length}', 'differ',
                  highlight: differ.isNotEmpty),
            ],
          ),
          const SizedBox(height: PmSpace.s4),
          if (differ.isNotEmpty) ...[
            const PmSectionHeader('Check these first'),
            PmListGroup(children: [
              for (final e in differ)
                PmListRow(
                  title: e.productName,
                  subtitle: [
                    e.result,
                    if (e.expectation != null)
                      e.expectation!.replaceFirst('Expect', 'expected'),
                  ].join(' · '),
                  trailing: PmStatusChip(
                    label: e.differenceLabel ?? '',
                    tone: e.differenceTone,
                    icon: Icons.error_outline,
                  ),
                  showChevron: false,
                  onTap: () => Navigator.pop(context, e.id),
                ),
            ]),
            const SizedBox(height: PmSpace.s4),
          ] else
            const PmBanner(
              tone: PmTone.success,
              title: 'Everything matches',
              message: 'No product is outside what was expected.',
            ),
          if (match.isNotEmpty)
            PmListGroup(children: [
              PmListRow(
                title:
                    '${match.length} ${match.length == 1 ? 'product matches' : 'products match'}',
                leading: Container(
                  width: 28,
                  height: 28,
                  decoration:
                      BoxDecoration(color: c.success, shape: BoxShape.circle),
                  child: Icon(Icons.check, size: 18, color: c.onSuccess),
                ),
                trailing: Icon(
                    _showMatches ? Icons.expand_less : Icons.expand_more,
                    color: c.inkMuted),
                showChevron: false,
                onTap: () => setState(() => _showMatches = !_showMatches),
              ),
              if (_showMatches)
                for (final e in match)
                  PmListRow(
                    title: e.productName,
                    subtitle: e.result,
                    showChevron: false,
                    onTap: () => Navigator.pop(context, e.id),
                  ),
            ]),
        ],
      ),
      bottomNavigationBar: PmActionBar(
        note: widget.canFinalise
            ? 'Tap a product to count it again.'
            : widget.cannotFinaliseReason,
        children: [
          FilledButton(
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(PmSize.controlLg)),
            onPressed: !widget.canFinalise || _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    final done = await widget.onFinalise();
                    if (!context.mounted) return;
                    setState(() => _busy = false);
                    if (done) Navigator.pop(context, true);
                  },
            child: Text('Finalise ${stage.toLowerCase()}'),
          ),
        ],
      ),
    );
  }
}
