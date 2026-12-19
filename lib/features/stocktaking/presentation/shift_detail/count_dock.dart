part of '../shift_detail_screen.dart';

/// The pinned bottom of the screen: scale dock, station dock or action bar.
mixin _CountDock
    on _ShiftDetailBase, _SealedActions, _CountActions, _ShiftActions {
  /// The bottom of the screen: the one next action, pinned.
  Widget? _dock(
    ShiftDetail detail,
    CountSession? session,
    Map<String, dynamic>? sessionMap,
    String? bluetoothIdentifier,
  ) {
    if (session != null && sessionMap != null) {
      if (bluetoothIdentifier != null && ref.can('counts.perform')) {
        return BluetoothCountPanel(
          key: ValueKey('${session.id}-$_qrTracking'),
          session: sessionMap,
          identifier: bluetoothIdentifier,
          paused: _busy,
          qrTracking: _qrTracking,
          productRequest: _weighRequest,
          onRecordSealed: ([product]) => _recordSealed(sessionMap, product),
          onRefresh: () async {
            if (_data != null) {
              final data =
                  await ref.read(offlineCountSyncProvider).overlay(_data!);
              if (mounted) setState(() => _data = data);
            }
            unawaited(_load());
          },
        );
      }
      if (bluetoothIdentifier == null && _qrTracking) {
        return _stationDock(session, sessionMap);
      }
      if (ref.can('counts.perform')) {
        final idle = session.candidate.isIdle;
        return PmActionBar(children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(PmSize.controlLg)),
            onPressed:
                _busy || !idle ? null : () => _scanSealedBarcode(sessionMap),
            icon: const Icon(Icons.barcode_reader),
            label: const Text('Scan sealed bottle'),
          ),
          const SizedBox(height: PmSpace.s2),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed:
                    _busy || !idle ? null : () => _recordSealed(sessionMap),
                child: const Text('Count sealed'),
              ),
            ),
            if (!_qrTracking && ref.can('counts.override')) ...[
              const SizedBox(width: PmSpace.s2),
              Expanded(
                child: OutlinedButton(
                  onPressed:
                      _busy ? null : () => _productManualWeight(sessionMap),
                  child: const Text('Weight by hand'),
                ),
              ),
            ],
          ]),
        ]);
      }
      return null;
    }
    if (detail.isTrading) {
      final canMove = ref.can('stock.move');
      final canAdjust = ref.can('stock.adjust');
      return PmActionBar(children: [
        FilledButton(
          style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(PmSize.controlLg)),
          onPressed: _busy || !ref.can('counts.perform') ? null : _closing,
          child: const Text('Start closing count'),
        ),
        if (canAdjust || canMove) ...[
          const SizedBox(height: PmSpace.s2),
          Row(children: [
            if (canAdjust)
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _adjust,
                  icon: const Icon(Icons.swap_vert, size: 18),
                  label: const Text('Record movement'),
                ),
              ),
            if (canAdjust && canMove) const SizedBox(width: PmSpace.s2),
            if (canMove)
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _transfer,
                  icon: const Icon(Icons.compare_arrows, size: 18),
                  label: const Text('Transfer stock'),
                ),
              ),
          ]),
        ],
      ]);
    }
    return null;
  }

  /// Coaster or station placements (QR tracking without a phone scale).
  Widget _stationDock(CountSession session, Map<String, dynamic> sessionMap) {
    final pm = context.pm;
    final cand = session.candidate;
    final perform = ref.can('counts.perform');
    final (PmDockState state, String strip) = switch (cand.state) {
      'Idle' => (PmDockState.clear, 'Ready'),
      'ReadyToAccept' => (PmDockState.stable, 'Stable'),
      'AcceptedAwaitingRemoval' => (PmDockState.saved, 'Saved'),
      'UnknownTag' => (PmDockState.notClear, 'Unknown bottle'),
      _ => (PmDockState.settling, 'Hold still'),
    };
    final ml = cand.quantityMl;
    return PmScaleDock(
      state: state,
      stripLabel: strip,
      stripTrailing:
          cand.weightG == null ? null : PmFormat.grams(cand.weightG!),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (cand.state == 'Idle')
            const PmDockStep('Place a bottle',
                hint: 'Stand it on the coaster. The sticker is read for you.')
          else if (cand.state == 'AcceptedAwaitingRemoval')
            PmDockStep('Lift the bottle off',
                hint: cand.productName == null
                    ? null
                    : '${cand.productName} is counted.')
          else ...[
            if (cand.productName != null)
              Text(cand.productName!,
                  style: PmText.subtitle.copyWith(color: pm.onInverse)),
            if (ml != null)
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(PmFormat.count(ml),
                      style: PmText.metric2xl.copyWith(
                          color: state == PmDockState.stable
                              ? pm.onInverse
                              : pm.onInverseMuted)),
                  const SizedBox(width: PmSpace.s1),
                  Text('ml',
                      style:
                          PmText.metricMd.copyWith(color: pm.onInverseMuted)),
                ],
              ),
          ],
          if (cand.issue != null) InlineErrorBanner(message: cand.issue!),
          if (perform && cand.state == 'ReadyToAccept') ...[
            const SizedBox(height: PmSpace.s3),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(PmSize.controlLg)),
              onPressed: _busy
                  ? null
                  : () => _run(
                        () => _repo.command(
                          'sessions/${session.id}/accept',
                          {'placementId': cand.placementId},
                        ),
                      ),
              icon: const Icon(Icons.check),
              label: const Text('Accept and next'),
            ),
          ],
          if (cand.state == 'UnknownTag' && cand.tag != null) ...[
            const SizedBox(height: PmSpace.s3),
            OutlinedButton(
              onPressed:
                  _busy ? null : () => _registerCandidate(sessionMap, cand.raw),
              child: const Text('Receive this bottle'),
            ),
          ],
        ],
      ),
    );
  }
}
