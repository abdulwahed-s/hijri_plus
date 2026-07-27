import 'package:hijri_plus/hijri_plus.dart';

void main() {
  final calendar = UmmAlQuraCalendar();
  final hijri = calendar.toHijri(GregorianDate(2024, 11, 3));
  print('${hijri.date.format('dd/mm/yyyy')} (${hijri.source.name})');
}
