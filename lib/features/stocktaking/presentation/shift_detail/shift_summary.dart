part of '../shift_detail_screen.dart';

/// In-service card, closed-shift report and history.
mixin _ShiftSummary on _ShiftDetailBase {
  List<Widget> _tradingInfo(ShiftDetail detail) => [
        PmHero(
          overline: 'In service',
          title: detail.name,
          subtitle: 'Opening count done',
          footer: const Text(
              'Record any movements during service. Start the closing count when service ends.'),
        ),
      ];

  List<Widget> _report(List<ShiftReportRow> rows) {
    final c = context.pm;
    final differ = rows.where((r) => r.differs).toList()
      ..sort((a, b) => b.varianceMl.abs().compareTo(a.varianceMl.abs()));
    final match = rows.where((r) => !r.differs).toList();
    final total = rows.fold<double>(0, (s, r) => s + r.varianceMl);
    return [
      PmHero(
        overline: 'Shift closed',
        stats: [
          PmHeroStat('${rows.length}', 'products'),
          PmHeroStat('${match.length}', 'match'),
          PmHeroStat(PmFormat.signedMl(total), 'difference',
              highlight: differ.isNotEmpty),
        ],
        footer: const Text('Quantities are locked.'),
      ),
      const SizedBox(height: PmSpace.s4),
      if (differ.isNotEmpty) ...[
        const PmSectionHeader('Differences'),
        PmListGroup(children: [
          for (final r in differ)
            PmListRow(
              title: r.productName,
              subtitle:
                  'Counted ${PmFormat.ml(r.physicalMl)} · sold ${PmFormat.ml(r.salesMl)}'
                  '${r.nonSaleMl != 0 ? ' · other ${PmFormat.ml(r.nonSaleMl)}' : ''}',
              trailing: PmStatusChip(
                label: PmFormat.signedMl(r.varianceMl),
                tone: r.varianceMl < 0 ? PmTone.danger : PmTone.attention,
                icon: Icons.error_outline,
              ),
            ),
        ]),
        const SizedBox(height: PmSpace.s3),
      ],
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
          ),
        ]),
    ];
  }

  Widget _history(ShiftDetail detail) {
    final adjustments = detail.adjustments;
    final audit = detail.audit;
    return PmCard(
      padding: EdgeInsets.zero,
      child: Column(children: [
        ExpansionTile(
          title: const Text('Movements and sales'),
          children: adjustments.isEmpty
              ? [
                  const Padding(
                    padding: EdgeInsets.all(PmSpace.s3),
                    child: Text('No movements recorded.'),
                  ),
                ]
              : adjustments
                  .map(
                    (a) => ListTile(
                      title: Text(
                          '${StatusWords.sentence('${a['kind']}')} · ${PmFormat.ml((a['quantityMl'] as num?) ?? 0)}'),
                      subtitle: Text('${a['reason']}'),
                      trailing: const Icon(Icons.chevron_right, size: 18),
                      onTap: () => showDetailsDialog(
                        context,
                        title:
                            '${StatusWords.sentence('${a['kind']}')} · ${PmFormat.ml((a['quantityMl'] as num?) ?? 0)}',
                        details: [
                          ('Reason', '${a['reason']}'),
                          ('Reference', '${a['reference']}'),
                        ],
                      ),
                    ),
                  )
                  .toList(),
        ),
        const Divider(height: 1),
        ExpansionTile(
          title: const Text('Audit history'),
          children: audit.isEmpty
              ? [
                  const Padding(
                    padding: EdgeInsets.all(PmSpace.s3),
                    child: Text('No audit entries yet.'),
                  ),
                ]
              : audit
                  .map(
                    (a) => ListTile(
                      title: Text('${a['action']}'),
                      subtitle: Text('${a['detail']}'),
                      onTap: () => showDetailsDialog(
                        context,
                        title: '${a['action']}',
                        details: [
                          ('Time', '${a['at']}'),
                          ('Detail', '${a['detail']}'),
                        ],
                      ),
                    ),
                  )
                  .toList(),
        ),
      ]),
    );
  }
}
