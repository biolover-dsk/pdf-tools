import 'package:flutter/material.dart';
import 'home.dart';
import 'theme.dart';

void main() => runApp(const PdfToolsApp());

class PdfToolsApp extends StatelessWidget {
  const PdfToolsApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PDF Tools',
      debugShowCheckedModeBanner: false,
      theme: appTheme,
      home: const Home(),
    );
  }
}
