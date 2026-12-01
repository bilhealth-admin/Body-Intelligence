import 'package:flutter/material.dart';

abstract final class DailyMealMacroPalette {
  static const light = [
    Color(0xFF0A8F88),
    Color(0xFF6F1096),
    Color(0xFFC56A00),
  ];
  static const dark = [Color(0xFF63D5C4), Color(0xFFC795EE), Color(0xFFFFC16F)];
  static List<Color> forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;
}
