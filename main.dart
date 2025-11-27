import 'package:flutter/material.dart';
import 'package:mybooks/core/app_theme.dart';
import 'package:mybooks/presentation/providers/theme_provider.dart';
import 'package:mybooks/presentation/screens/home_screen.dart';
import 'package:mybooks/presentation/screens/splash_screen.dart';
import 'package:provider/provider.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<ThemeProvider>(
      create: (context) => ThemeProvider(),
      child: Consumer<ThemeProvider>(
        builder: (context, themeProvider, child) {
          return MaterialApp(
            title: 'مكتبتي',
            debugShowCheckedModeBanner: false,
            themeMode: themeProvider.themeMode,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            // عرض SplashScreen أولاً ثم الانتقال إلى HomeScreen
            home: SplashScreen(nextScreen: const HomeScreen()),

          );
        },
      ),
    );
  }
}
