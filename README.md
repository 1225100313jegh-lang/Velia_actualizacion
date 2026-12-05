# Velia

Velia es una aplicación móvil para Android, desarrollada con Flutter, que ayuda a las personas adultas mayores y a sus familias a organizar el cuidado diario.

## Funciones

- **Familia:** administra perfiles, contactos, medicamentos, rutinas, horarios de bienestar, citas y accesibilidad.
- **Persona adulta mayor:** inicia sesión con un PIN de seis dígitos, consulta su rutina y sus citas, y confirma su bienestar.
- **Familiares invitados:** consultan un perfil mediante un código de un solo uso que vence en 24 horas.
- **Administración:** consulta perfiles y puede archivarlos o restaurarlos.
- **Accesibilidad y emergencias:** ofrece texto ampliable, alto contraste, lectura en voz alta y acceso para llamar al contacto de emergencia.
- **Avisos:** programa recordatorios locales de rutinas y citas hasta siete días por adelantado. No usa notificaciones push.

## Requisitos

- Flutter con Dart `>=3.0.0 <4.0.0`.
- Android SDK y un dispositivo o emulador Android.
- Un proyecto de Supabase con Auth y Postgres.
- Supabase CLI para desplegar la función de PIN.
- Google Sign-In requiere configurar su proveedor en Supabase y proporcionar el Client ID web.

## Instalación y ejecución

1. Instala las dependencias:

   ```bash
   flutter pub get
   ```

2. Ejecuta [`supabase/schema.sql`](supabase/schema.sql) en el proyecto de Supabase.
3. Despliega `supabase/functions/provision-adult` y configura `SUPABASE_SERVICE_ROLE_KEY` como secreto del servidor. Esta clave no debe incluirse en la aplicación.
4. Inicia la app con la URL y la clave publicable de Supabase:

   ```powershell
   flutter run --dart-define="SUPABASE_URL=https://TU-PROYECTO.supabase.co" --dart-define="SUPABASE_PUBLISHABLE_KEY=TU_CLAVE_PUBLICABLE"
   ```

   Para habilitar Google Sign-In en Android, agrega `--dart-define="GOOGLE_WEB_CLIENT_ID=TU_CLIENT_ID_WEB"` al comando.

5. Para crear un APK de lanzamiento, configura la firma en `android/key.properties` usando `android/key.properties.example` y ejecuta `flutter build apk --release`.

## Estructura

```text
android/                  Plataforma Android
assets/                   Recursos gráficos
docs/                     Aviso de privacidad
lib/config/               Configuración de servicios
lib/datos/                Frases y datos de ejemplo
lib/modelos/              Modelos de datos
lib/pantallas/            Pantallas de la aplicación
lib/servicios/            Supabase, avisos y lectura en voz alta
lib/tema/                 Estilos
lib/utilidades/            Validación y navegación
lib/widgets/              Componentes reutilizables
migration/                Migración de datos heredados
supabase/                 Esquema, cambios y funciones de servidor
test/                     Pruebas automatizadas
```

La app usa Supabase para cuentas y datos. El acceso a información de salud requiere consentimiento. Velia organiza información y recordatorios, pero no ofrece diagnósticos médicos. El [aviso de privacidad](docs/AVISO_PRIVACIDAD_BORRADOR.md) es un borrador pendiente de revisión.
