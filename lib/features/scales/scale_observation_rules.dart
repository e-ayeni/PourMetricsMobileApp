// LeFu Hamburger throttles identical advertisements for 2500 ms. Four actual
// callbacks need more than five seconds. Match backend BluetoothObservationRules.
const bluetoothStableWindowMs = 15000;
const bluetoothMaxObservationGapMs = 5000;
