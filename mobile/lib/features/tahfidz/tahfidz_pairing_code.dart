final _tahfidzQr = RegExp(r'^halaqah:tahfidz:v1:[0-9a-f]{64}$');
final _manualCode = RegExp(r'^[A-HJ-NP-Za-hj-np-z2-9]{8}$');

String? parseTahfidzPairingQr(String value) {
  return value.length == 83 && _tahfidzQr.hasMatch(value) ? value : null;
}

String? normalizeTahfidzManualCode(String value) {
  final code = value.trim();
  return code.length == 8 && _manualCode.hasMatch(code)
      ? code.toUpperCase()
      : null;
}
