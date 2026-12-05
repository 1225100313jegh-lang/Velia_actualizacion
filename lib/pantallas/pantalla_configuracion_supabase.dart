import 'package:flutter/material.dart';
import '../tema/colores.dart';

class PantallaConfiguracionSupabase extends StatelessWidget {
  const PantallaConfiguracionSupabase({super.key, this.error});
  final String? error;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.all(24),
                shrinkWrap: true,
                children: [
                  const Icon(Icons.cloud_sync, size: 72, color: colorNaranja),
                  const SizedBox(height: 16),
                  const Text('Supabase aún no está conectado',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  const Text(
                    'Configura SUPABASE_URL y SUPABASE_PUBLISHABLE_KEY al compilar Velia. Revisa la guía de migración del proyecto.',
                    textAlign: TextAlign.center,
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 16),
                    Card(
                      color: Theme.of(context).colorScheme.errorContainer,
                      child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: SelectableText(error!)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
}
