import 'package:flutter/material.dart';
import 'auth_screen.dart';

void main() {
  runApp(const AppSanitario());
}

class AppSanitario extends StatelessWidget {
  const AppSanitario({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '112 Sanitario',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const AuthScreen(
      apiUrl: 'http://34.253.186.253:8000',
),
    );
  }
}