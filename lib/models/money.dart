/// Currencies a shop can price in. The backend holds the same list.
enum Currency {
  kes('KES', 'Kenyan shilling'),
  ugx('UGX', 'Ugandan shilling', decimals: 0),
  tzs('TZS', 'Tanzanian shilling'),
  rwf('RWF', 'Rwandan franc', decimals: 0),
  etb('ETB', 'Ethiopian birr'),
  ngn('NGN', 'Nigerian naira'),
  ghs('GHS', 'Ghanaian cedi'),
  zar('ZAR', 'South African rand'),
  usd('USD', 'US dollar'),
  eur('EUR', 'Euro'),
  gbp('GBP', 'British pound');

  const Currency(this.code, this.label, {this.decimals = 2});

  final String code;
  final String label;

  /// Digits after the decimal point.
  final int decimals;

  static const standard = Currency.kes;

  static Currency fromCode(String code) =>
      values.firstWhere((c) => c.code == code);

  int get _scale => decimals == 0 ? 1 : 100;

  /// Reads a typed price such as `1,250`, `1250.5` or `3,50` into the smallest
  /// unit. Returns null if it isn't a price above zero in this currency.
  int? parse(String input) {
    var text = input.trim();
    if (RegExp(r'^\d{1,3}(,\d{3})+(\.\d+)?$').hasMatch(text)) {
      text = text.replaceAll(',', '');
    } else {
      text = text.replaceFirst(',', '.');
    }
    final match = RegExp(r'^(\d{1,10})(?:\.(\d{1,2}))?$').firstMatch(text);
    if (match == null) return null;
    final fraction = match[2] ?? '';
    if (fraction.length > decimals) return null;
    final minor = int.parse(match[1]!) * _scale +
        (fraction.isEmpty ? 0 : int.parse(fraction.padRight(decimals, '0')));
    return minor > 0 ? minor : null;
  }

  /// `1,250` or `1,250.50`, without the currency code.
  String amount(int minor) {
    final whole = (minor ~/ _scale)
        .toString()
        .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
    final rest = minor % _scale;
    return rest == 0 ? whole : '$whole.${rest.toString().padLeft(2, '0')}';
  }

  /// `KES 1,250`.
  String format(int minor) => '$code ${amount(minor)}';
}
