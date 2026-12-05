import 'package:flutter/material.dart';
import '../servicios/servicio_nube_velia.dart';
import '../tema/colores.dart';

class PantallaNuevaContrasena extends StatefulWidget {
  const PantallaNuevaContrasena({super.key});

  @override
  State<PantallaNuevaContrasena> createState() => _PantallaNuevaContrasenaState();
}

class _PantallaNuevaContrasenaState extends State<PantallaNuevaContrasena> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _loading = false;
  String? _error;
  String? _success;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_password.text.length < 8 || _password.text != _confirm.text) {
      setState(() => _error = _password.text.length < 8
          ? 'La contraseña debe tener al menos 8 caracteres.'
          : 'Las contraseñas no coinciden.');
      return;
    }
    setState(() { _loading = true; _error = null; _success = null; });
    try {
      await ServicioNubeVelia.instancia.actualizarContrasena(_password.text);
      if (mounted) setState(() => _success = 'Contraseña actualizada. Ya puedes iniciar sesión.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Nueva contraseña')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                const Icon(Icons.lock_reset, size: 68, color: colorNaranja),
                const SizedBox(height: 16),
                const Text('Crea una contraseña nueva',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                const SizedBox(height: 24),
                TextField(
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Nueva contraseña', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _confirm,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Repite la contraseña', border: OutlineInputBorder()),
                ),
                if (_error != null) Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
                if (_success != null) Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_success!, style: const TextStyle(color: Colors.green)),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: _loading ? null : _save,
                  child: Text(_loading ? 'Guardando…' : 'Guardar contraseña'),
                ),
              ],
            ),
          ),
        ),
      );
}
