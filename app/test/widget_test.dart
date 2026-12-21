import 'package:elaraby_app/main.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'bootstrap app renders 4d smoke test screen and links to elaraby_engine',
    (WidgetTester tester) async {
      const builder = AndroidSingboxConfigBuilder();
      expect(builder.options.proxyTag, 'proxy');
      expect(
        EngineConnectionState.disconnected().status,
        EngineConnectionStatus.disconnected,
      );

      await tester.pumpWidget(const ElarabyBootstrapApp());
      await tester.pump();

      expect(find.text('ELARABY VPN - 4d Smoke Test'), findsOneWidget);
      expect(find.text('Status: disconnected'), findsOneWidget);
      expect(find.text('Check External IP'), findsOneWidget);
    },
  );
}