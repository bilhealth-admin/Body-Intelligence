import '../../../data/database/app_database.dart';

/// User-reviewed support draft for the catalog item shown in Add Food.
Uri foodReportDraft(Food food) {
  final name = _oneLine(food.name);
  final source = _oneLine(food.source);
  final barcode = food.barcode?.trim();
  final lines = [
    'Food: $name',
    'Source: $source',
    if (barcode != null && RegExp(r'^\d{8,14}$').hasMatch(barcode))
      'Barcode: $barcode',
    '',
    'What should be corrected?',
    '',
  ];
  final subject = Uri.encodeComponent('Food data correction');
  final body = Uri.encodeComponent(lines.join('\n'));
  return Uri(
    scheme: 'mailto',
    path: 'support@bilhealth.com',
    query: 'subject=$subject&body=$body',
  );
}

String _oneLine(String value) {
  final cleaned = value
      .replaceAll(RegExp(r'[\u0000-\u001f\u007f]'), ' ')
      .trim();
  return String.fromCharCodes(cleaned.runes.take(160));
}
