import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/local_date.dart';

const periodColor = Color(0xFFE5484D);
const fertileColor = Color(0xFF12A594);

String formatLong(LocalDate d) => DateFormat.yMMMMEEEEd().format(d.toDateTime());
String formatShort(LocalDate d) => DateFormat.MMMd().format(d.toDateTime());
String formatMonth(LocalDate d) => DateFormat.yMMMM().format(d.toDateTime());

String days(int n) => n == 1 ? '1 day' : '$n days';
