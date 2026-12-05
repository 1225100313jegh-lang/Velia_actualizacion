import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/supabase_options.dart';
import 'pantallas/pantalla_configuracion_supabase.dart';
import 'pantallas/pantalla_inicio_sesion.dart';
import 'pantallas/pantalla_nueva_contrasena.dart';
import 'pantallas/pantalla_principal_nube.dart';
import 'servicios/servicio_nube_velia.dart';
import 'tema/colores.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String? error;
  if (SupabaseOptionsVelia.configured) {
    try {
      await Supabase.initialize(
        url: SupabaseOptionsVelia.url,
        publishableKey: SupabaseOptionsVelia.publishableKey,
      );
      await ServicioNubeVelia.instancia.inicializar();
    } catch (e) {
      error = e.toString();
    }
  }
  runApp(AplicacionVelia(supabaseError: error));
}

class AplicacionVelia extends StatelessWidget {
  const AplicacionVelia({super.key, this.supabaseError});
  final String? supabaseError;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: ServicioNubeVelia.instancia,
        builder: (context, _) => MaterialApp(
          title: 'Velia',
          locale: const Locale('es', 'MX'),
          supportedLocales: const [Locale('es', 'MX')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: colorNaranja,
              primary: colorNaranja,
              contrastLevel:
                  ServicioNubeVelia.instancia.altoContraste ? 1.0 : 0.0,
            ),
            scaffoldBackgroundColor: colorFondo,
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler:
                  TextScaler.linear(ServicioNubeVelia.instancia.escalaTexto),
            ),
            child: child!,
          ),
          home: _ArranqueVelia(supabaseError: supabaseError),
        ),
      );
}

class _ArranqueVelia extends StatefulWidget {
  const _ArranqueVelia({this.supabaseError});
  final String? supabaseError;
  @override
  State<_ArranqueVelia> createState() => _ArranqueVeliaState();
}

class _ArranqueVeliaState extends State<_ArranqueVelia> {
  bool _termino = false;
  @override
  void initState() {
    super.initState();
    Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _termino = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_termino) {
      return Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircleAvatar(
                radius: 48,
                backgroundColor: colorNaranja,
                child: Image.asset(
                  'assets/velia_icon_foreground.png',
                  width: 72,
                  height: 72,
                  fit: BoxFit.contain,
                )),
            const SizedBox(height: 14),
            Text('Velia',
                style: TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.bold,
                    color: colorNaranja)),
          ]),
        ),
      );
    }
    if (!SupabaseOptionsVelia.configured) {
      return const PantallaConfiguracionSupabase();
    }
    if (widget.supabaseError != null) {
      return PantallaConfiguracionSupabase(error: widget.supabaseError);
    }
    return const _PuertaVelia();
  }
}

class _PuertaVelia extends StatelessWidget {
  const _PuertaVelia();

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: ServicioNubeVelia.instancia,
        builder: (context, _) {
          final service = ServicioNubeVelia.instancia;
          if (service.recuperandoContrasena) {
            return const PantallaNuevaContrasena();
          }
          if (service.usuarioAuth == null || service.cuenta == null) {
            return const PantallaInicioSesion();
          }
          return const PantallaPrincipalNube();
        },
      );
}
