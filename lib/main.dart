import 'package:flutter/material.dart';

import 'package:mentorix/app.dart';
import 'package:mentorix/utils/app_controller.dart';
import 'package:mentorix/data/app_database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppController.instance.load();
  await AppDatabase.instance.init();
  runApp(MentorixApp(controller: AppController.instance));
}
