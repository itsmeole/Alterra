import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const accentColors = [Color(0xFF233DFF), Color(0xFFFFBC50), Color(0xFFE23B59), Color(0xFFFF9C42)];

/// The few choices remembered between launches, kept in Android's preferences.
class Prefs {
  static const _channel = MethodChannel('task_manajer/native');

  final accepted = ValueNotifier(false);
  final accent = ValueNotifier(accentColors.first);
  final grid = ValueNotifier(false);

  Future<void> load() async {
    final map = (await _channel.invokeMapMethod<String, dynamic>('getPrefs'))!;
    accepted.value = map['accepted'] == true;
    grid.value = map['grid'] == true;
    if (map['accent'] case final int value) accent.value = Color(value);
  }

  Future<void> accept() async {
    await _channel.invokeMethod('setPrefs', {'accepted': true});
    accepted.value = true;
  }

  Future<void> setGrid(bool value) async {
    grid.value = value;
    await _channel.invokeMethod('setPrefs', {'grid': value});
  }

  Future<void> setAccent(Color color) async {
    accent.value = color;
    await _channel.invokeMethod('setPrefs', {'accent': color.toARGB32()});
  }
}

final prefs = Prefs();
