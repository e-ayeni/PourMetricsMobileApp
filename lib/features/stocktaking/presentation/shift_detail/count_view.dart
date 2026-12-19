part of '../shift_detail_screen.dart';

/// The count screen: header, filter pills, count rows and the row sheet.
mixin _CountView
    on
        _ShiftDetailBase,
        _SealedActions,
        _CountActions,
        _ShiftActions,
        _CountDock,
        _ShiftSummary {
  @override
  Widget build(BuildContext context) {
    final detail = _data == null ? null : ShiftDetail.fromJson(_data!);
    final sessionMap = _session;
    final session =
        sessionMap == null ? null : CountSession.fromJson(sessionMap);
    final status = detail?.status;
    final station = session == null
        ? null
        : _stations.where((d) => d['id'] == session.deviceId).firstOrNull;
    final bluetoothIdentifier = station?['bluetoothIdentifier'] as String?;
    final candidate = session?.candidate;
    final idle = candidate?.isIdle ?? true;

    final menuItems = <PopupMenuEntry<String>>[];
    if (detail != null) {
      if (session != null &&
          bluetoothIdentifier == null &&
          ref.can('counts.override') &&
          idle) {
        menuItems.add(const PopupMenuItem(
            value: 'manual', child: Text('Enter a reading by hand')));
      }
      if (status == 'Trading' && ref.can('stock.move')) {
        menuItems.add(const PopupMenuItem(
            value: 'transfer', child: Text('Transfer to another area')));
      }
      if (['Trading', 'Closing'].contains(status) && ref.can('stock.adjust')) {
        menuItems.add(const PopupMenuItem(
            value: 'adjust', child: Text('Record movement or sales')));
      }
      if (['Trading', 'Closing'].contains(status) && ref.can('sales.import')) {
        menuItems.add(const PopupMenuItem(
            value: 'import', child: Text('Import sales CSV')));
      }
      if (kDebugMode &&
          _data!['simulatorAvailable'] == true &&
          session != null) {
        menuItems.add(const PopupMenuItem(
            value: 'sim_place', child: Text('Place simulated bottle')));
        if (candidate?.placementId != null) {
          menuItems.add(const PopupMenuItem(
              value: 'sim_remove', child: Text('Remove simulated bottle')));
        }
      }
      if (ref.can('counts.approve') && !(detail.isEnded)) {
        menuItems.add(
            const PopupMenuItem(value: 'cancel', child: Text('Cancel shift')));
      }
    }

    final title = session != null
        ? StatusWords.stage(session.stage)
        : (detail?.name ?? 'Count bottles');

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(title),
        actions: [
          const HelpIconButton(
            title: 'Counting help',
            points: _countingHelpPoints,
          ),
          if (menuItems.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: 'Shift actions',
              enabled: !_busy,
              onSelected: (action) {
                switch (action) {
                  case 'manual':
                    if (sessionMap != null) _manual(sessionMap);
                  case 'transfer':
                    _transfer();
                  case 'adjust':
                    _adjust();
                  case 'import':
                    _importSales();
                  case 'cancel':
                    _cancelShift();
                  case 'sim_place':
                    if (sessionMap != null) _simulate(sessionMap);
                  case 'sim_remove':
                    if (session != null && candidate?.placementId != null) {
                      _run(
                        () => _repo.command(
                          'sessions/${session.id}/simulate',
                          {
                            'placementId': candidate!.placementId,
                            'eventId': newStocktakeId(),
                            'tag': null,
                            'weightG': 0,
                            'measuredAt':
                                DateTime.now().toUtc().toIso8601String(),
                            'removed': true,
                          },
                        ),
                      );
                    }
                }
              },
              itemBuilder: (_) => menuItems,
            ),
        ],
      ),
      body: detail == null
          ? (_error == null
              ? const Center(child: CircularProgressIndicator())
              : ErrorView(
                  message: _error!,
                  onRetry: () => _load(setup: true),
                ))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (session != null) _countHeader(detail, session),
                if (_busy) const LinearProgressIndicator(minHeight: 2),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () => _load(setup: true),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(
                          PmSpace.s4, PmSpace.s2, PmSpace.s4, PmSpace.s6),
                      children: [
                        if (_error != null) InlineErrorBanner(message: _error!),
                        if (_pendingAdjustment != null) ...[
                          const PmBanner(
                            tone: PmTone.attention,
                            title: 'A movement did not finish saving',
                            message:
                                'Nothing was lost. Retry and it will not be recorded twice.',
                          ),
                          OutlinedButton(
                            onPressed: _busy ? null : _retryAdjustment,
                            child: const Text('Retry pending movement'),
                          ),
                          const SizedBox(height: PmSpace.s3),
                        ],
                        if (session != null)
                          ..._countList(session, sessionMap!)
                        else if (detail.isTrading)
                          ..._tradingInfo(detail)
                        else if (detail.report != null)
                          ..._report(detail.report!)
                        else
                          PmBanner(
                            tone:
                                StatusWords.shift(status).tone == PmTone.neutral
                                    ? PmTone.neutral
                                    : PmTone.info,
                            title: StatusWords.shift(status).label,
                          ),
                        const SizedBox(height: PmSpace.s4),
                        _history(detail),
                      ],
                    ),
                  ),
                ),
              ],
            ),
      bottomNavigationBar: detail == null
          ? null
          : _dock(detail, session, sessionMap, bluetoothIdentifier),
    );
  }

  Widget _countHeader(ShiftDetail detail, CountSession session) {
    final entries = session.entries;
    final counted = entries.where((e) => e.isCounted).length;
    final check = entries.where((e) => e.needsCheck).length;
    return Padding(
      padding: const EdgeInsets.only(top: PmSpace.s1, bottom: PmSpace.s2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PmSpace.s4),
            child: PmProgressHeader(
              done: counted,
              total: entries.length,
              label: [
                'counted',
                if (detail.areaName != null) detail.areaName!,
                if (entries.any((e) => e.isOnPhone))
                  '${entries.where((e) => e.isOnPhone).length} on phone',
              ].join(' · '),
            ),
          ),
          const SizedBox(height: PmSpace.s2),
          PmFilterBar<_CountFilter>(
            value: _filter,
            onChanged: (f) => setState(() => _filter = f),
            options: [
              PmFilterOption(_CountFilter.toCount, 'To count',
                  count: entries.length - counted),
              PmFilterOption(_CountFilter.counted, 'Counted', count: counted),
              PmFilterOption(_CountFilter.check, 'Check',
                  count: check, alert: true),
            ],
          ),
        ],
      ),
    );
  }

  String? _imageFor(String productId) =>
      _products.where((p) => p['id'] == productId).firstOrNull?['imageUrl']
          as String?;

  List<Widget> _countList(CountSession session, Map<String, dynamic> raw) {
    final entries = session.entries;
    final idle = session.candidate.isIdle;
    final perform = ref.can('counts.perform');
    final override = ref.can('counts.override');
    final canAct = perform && idle && !_busy;
    final shown = switch (_filter) {
      _CountFilter.toCount => entries.where((e) => !e.isCounted).toList(),
      _CountFilter.counted => entries.where((e) => e.isCounted).toList(),
      _CountFilter.check => entries.where((e) => e.needsCheck).toList(),
    };
    final allCounted = session.allCounted;
    final canApprove = ref.can('counts.approve');
    final unsettledCandidate = !idle;
    String? finaliseReason;
    if (entries.isEmpty) {
      finaliseReason = 'Nothing has been counted yet.';
    } else if (!allCounted) {
      final left = entries.length - session.countedCount;
      finaliseReason = '$left ${left == 1 ? 'line' : 'lines'} still to count.';
    } else if (unsettledCandidate) {
      finaliseReason = 'Lift the bottle off the scale first.';
    } else if (!canApprove) {
      finaliseReason = 'Everything is counted. Ask a manager to finalise.';
    }

    return [
      if (shown.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: PmSpace.s6),
          child: Text(
            switch (_filter) {
              _CountFilter.toCount => entries.isEmpty
                  ? 'Nothing to count in this area yet. Scan a bottle or count sealed stock to start.'
                  : 'All counted.',
              _CountFilter.counted => 'Nothing counted yet.',
              _CountFilter.check =>
                'Nothing to check. Counted lines match what was expected.',
            },
            textAlign: TextAlign.center,
            style: PmText.body.copyWith(color: context.pm.inkMuted),
          ),
        )
      else
        PmListGroup(children: [
          for (final e in shown)
            CountRow(
              key: ValueKey('count-${e.id}'),
              entry: e,
              imageUrl: _imageFor(e.productId),
              onConfirmSealed: canAct && (e.expectedSealed ?? 0) > 0
                  ? () => _quickConfirmSealed(raw, e.raw, e.expectedSealed!)
                  : null,
              onDifferent: canAct && (e.expectedSealed ?? 0) > 0
                  ? () => _recordSealed(raw, {'id': e.productId})
                  : null,
              onWeigh: canAct &&
                      !_qrTracking &&
                      (e.expectedOpen ?? 0) > 0 &&
                      _hasBluetoothScale(session)
                  ? () => _weighRequest.value = e.productId
                  : null,
              onNoneLeft: canAct && !_qrTracking && (e.expectedSealed ?? 0) == 0
                  ? () => _run(
                      () => _repo.confirmProductEmpty(session.id, e.productId))
                  : null,
              onOpen: () => _entryActions(session, raw, e,
                  perform: perform, override: override, idle: idle),
            ),
        ]),
      const SizedBox(height: PmSpace.s4),
      if (allCounted && entries.isNotEmpty)
        const PmBanner(
          tone: PmTone.success,
          title: 'Everything is counted',
          message: 'Review the differences, then finalise.',
        ),
      if (finaliseReason != null && allCounted)
        Padding(
          padding: const EdgeInsets.only(bottom: PmSpace.s2),
          child: Text(finaliseReason,
              textAlign: TextAlign.center,
              style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
        ),
      FilledButton(
        onPressed: finaliseReason == null && !_busy
            ? () => _openReview(session, raw)
            : null,
        child: const Text('Review and finalise'),
      ),
      if (finaliseReason != null && !allCounted)
        Padding(
          padding: const EdgeInsets.only(top: PmSpace.s2),
          child: Text(finaliseReason,
              textAlign: TextAlign.center,
              style: PmText.bodySm.copyWith(color: context.pm.inkMuted)),
        ),
      if (entries.isEmpty &&
          session.stage == 'Opening' &&
          ref.can('counts.approve')) ...[
        const SizedBox(height: PmSpace.s4),
        const NoticeBanner(
          message:
              'Need to receive stock first, or started this shift by mistake? Cancel the shift to unlock receiving.',
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : _cancelShift,
          icon: const Icon(Icons.cancel_outlined),
          label: const Text('Cancel shift'),
        ),
      ],
    ];
  }

  bool _hasBluetoothScale(CountSession session) =>
      _stations
          .where((d) => d['id'] == session.deviceId)
          .firstOrNull?['bluetoothIdentifier'] !=
      null;

  Future<void> _openReview(
      CountSession session, Map<String, dynamic> raw) async {
    final result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute(
        builder: (_) => CountReviewScreen(
          session: session,
          areaName: ShiftDetail.fromJson(_data!).areaName,
          canFinalise: ref.can('counts.approve'),
          cannotFinaliseReason: 'Ask a manager to finalise this count.',
          onFinalise: () => _finalise(raw),
        ),
      ),
    );
    if (!mounted || result is! String) return;
    final entry = session.entries.where((e) => e.id == result).firstOrNull;
    if (entry != null) {
      await _entryActions(session, raw, entry,
          perform: ref.can('counts.perform'),
          override: ref.can('counts.override'),
          idle: session.candidate.isIdle);
    }
  }

  Future<void> _entryActions(
    CountSession session,
    Map<String, dynamic> raw,
    CountEntry e, {
    required bool perform,
    required bool override,
    required bool idle,
  }) async {
    final can = !_busy && idle;
    final qrBottle = _qrTracking && e.kind != CountEntryKind.sealedCount;
    final actions = <(String, IconData, String)>[
      if (can && perform)
        (
          'sealed',
          Icons.inventory_2_outlined,
          e.kind == CountEntryKind.sealedCount && e.isCounted
              ? 'Change sealed count or photo'
              : 'Count sealed bottles'
        ),
      if (can && !qrBottle && !_qrTracking && perform && !e.isCounted)
        ('empty', Icons.block, 'None left (0 ml)'),
      if (can && override)
        ('manual', Icons.edit_outlined, 'Enter a reading by hand'),
      if (can && qrBottle && override)
        ('exception', Icons.report_outlined, 'Missing or broken bottle'),
      if (e.hasPhoto) ('photo', Icons.photo_outlined, 'View shelf photo'),
      if (can && !qrBottle && perform && e.isCounted)
        ('delete', Icons.delete_outline, 'Remove this count'),
      ('details', Icons.info_outline, 'Details'),
    ];
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  PmSpace.s5, 0, PmSpace.s5, PmSpace.s2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.productName, style: PmText.title),
                  Text(e.result,
                      style: PmText.bodySm.copyWith(color: sheet.pm.inkMuted)),
                ],
              ),
            ),
            for (final a in actions)
              ListTile(
                leading: Icon(a.$2),
                title: Text(a.$3),
                onTap: () => Navigator.pop(sheet, a.$1),
              ),
            const SizedBox(height: PmSpace.s2),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'sealed':
        await _recordSealed(raw, {'id': e.productId});
      case 'empty':
        await _run(() => _repo.confirmProductEmpty(session.id, e.productId));
      case 'manual':
        if (_qrTracking) {
          await _manual(raw, e.tag ?? '');
        } else {
          await _productManualWeight(raw, e.productId);
        }
      case 'exception':
        await _resolve(raw, e.raw);
      case 'photo':
        await _viewEntryPhoto(e.raw);
      case 'delete':
        await _run(() => _repo.deleteProductEntry(session.id, e.id));
      case 'details':
        if (!mounted) return;
        await showDetailsDialog(
          context,
          title: e.productName,
          details: [
            ('Counted', e.result),
            if (e.expectation != null) ('Expected', e.expectation!),
            if (e.differenceLabel != null) ('Difference', e.differenceLabel!),
            if (_qrTracking && e.tag != null) ('Bottle QR', e.tag!),
            if (e.source != null && e.source!.isNotEmpty)
              ('Recorded by', StatusWords.sentence(e.source!)),
            if (e.isOnPhone) ('Upload', 'Saved on this phone'),
            if (e.note != null) ('Note', e.note!),
          ],
        );
    }
  }
}
