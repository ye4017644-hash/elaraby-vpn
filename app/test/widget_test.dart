import 'package:elaraby_app/main.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('bootstrap app renders and links to elaraby_engine', (
    WidgetTester tester,
  ) async {
    const builder = AndroidSingboxConfigBuilder();
    expect(builder.options.proxyTag, 'proxy');
    expect(
      EngineConnectionState.disconnected().status,
      EngineConnectionStatus.disconnected,
    );

    await tester.pumpWidget(const ElarabyBootstrapApp());
    expect(find.text('ELARABY VPN (disconnected)'), findsOneWidget);
  });
}