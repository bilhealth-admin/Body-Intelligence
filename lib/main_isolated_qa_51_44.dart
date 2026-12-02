import 'app/environment/isolated_qa_51_44.dart';
import 'main.dart' as application;

Future<void> main() async {
  verifyIsolatedQaTarget();
  await application.main();
}
