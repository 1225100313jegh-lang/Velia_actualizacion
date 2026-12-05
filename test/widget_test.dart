import 'package:flutter_test/flutter_test.dart';
import 'package:velia/main.dart';

void main() {
  testWidgets('muestra el aviso de configuración cuando faltan dart-defines', (tester) async {
    await tester.pumpWidget(const AplicacionVelia());
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(find.textContaining('conectado'), findsOneWidget);
    expect(find.textContaining('SUPABASE_URL'), findsOneWidget);
  });
}
