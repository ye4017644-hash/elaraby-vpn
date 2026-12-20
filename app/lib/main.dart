import 'package:elaraby_engine/models/models.dart';
import 'package:material_ui/material_ui.dart';
void main() {
  runApp(const ElarabyBootstrapApp());
}

class ElarabyBootstrapApp extends StatelessWidget {
  const ElarabyBootstrapApp({super.key});

  @override
  Widget build(BuildContext context) {
    final initialState = EngineConnectionState.disconnected();
    return MaterialApp(
      title: 'ELARABY VPN',
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Text('ELARABY VPN (${initialState.status.name})'),
        ),
      ),
    );
  }
}