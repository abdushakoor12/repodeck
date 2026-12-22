// osprey: namespace=flutter_app
// osprey: module=Theme

import 'package:flutter/material.dart';

const int colBackground = 0xFFF6F8FA;
const int colPanel = 0xFFFFFFFF;
const int colBorder = 0xFFD0D7DE;
const int colInk = 0xFF1F2328;
const int colMuted = 0xFF656D76;
const int colAccent = 0xFF0969DA;
const int colSelected = 0xFFDDF4FF;
const int colHover = 0xFFEAEEF2;
const int colAdd = 0xFF1A7F37;
const int colAddBg = 0xFFE6FFEC;
const int colDel = 0xFFCF222E;
const int colDelBg = 0xFFFFEBE9;
const int colHunkBg = 0xFFDDF4FF;
const int colHunk = 0xFF0550AE;
const int colWhite = 0xFFFFFFFF;

/// Branch lines cycle through these colours.
int laneColor(int index) => switch (index % 8) {
  0 => 0xFF0969DA,
  1 => 0xFF1A7F37,
  2 => 0xFFBF3989,
  3 => 0xFFBC4C00,
  4 => 0xFF8250DF,
  5 => 0xFF0A7E8C,
  6 => 0xFFCF222E,
  _ => 0xFF9A6700,
};

int badgeColor(String badge) => switch (badge) {
  'A' => colAdd,
  'U' => colAdd,
  'D' => colDel,
  'R' => 0xFF8250DF,
  _ => 0xFF9A6700,
};
