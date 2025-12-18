import 'package:flutter/material.dart';
import 'heycaddy_home_page.dart';

void main() {
  runApp(const HeyCaddyApp());
}

class HeyCaddyApp extends StatelessWidget {
  const HeyCaddyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HeyCaddy',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
        useMaterial3: true,
      ),
      home: const HeyCaddyHomePage(),
    );
  }
}
