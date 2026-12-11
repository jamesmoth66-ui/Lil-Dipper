import 'package:intl/intl.dart';

import '../core/local_date.dart';

import 'design/tokens.dart';

const periodColor = LdColors.period;
const fertileColor = LdColors.fertile;

String formatLong(LocalDate d) => DateFormat.yMMMMEEEEd().format(d.toDateTime());
String formatShort(LocalDate d) => DateFormat.MMMd().format(d.toDateTime());
String formatMonth(LocalDate d) => DateFormat.yMMMM().format(d.toDateTime());

String days(int n) => n == 1 ? '1 day' : '$n days';
