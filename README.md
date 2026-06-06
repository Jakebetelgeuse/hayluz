# HayLuz Flutter

Version en Dart/Flutter para iOS y Android.

## Correr

```bash
flutter pub get
flutter run
```

Sin Firebase configurado, la app corre en modo local. Para activar el modo en vivo:

1. Crea un proyecto en Firebase Console.
2. Agrega una app iOS con bundle id `com.hayluz.app`.
3. Descarga `GoogleService-Info.plist`.
4. Coloca ese archivo en `ios/Runner/GoogleService-Info.plist`.
5. Abre `ios/Runner.xcworkspace` en Xcode y agrega el plist al target `Runner`.
6. Crea Firestore Database y publica las reglas de `../FIREBASE_RULES.rules`.

## iOS

```bash
flutter build ipa
```

Luego abre el flujo de Xcode/App Store Connect para TestFlight.

## Android

```bash
flutter build appbundle
```

El `.aab` se sube a Google Play Console.

## Funciones listas

- Mapa esquematico de Venezuela.
- Seleccion por estado.
- Reportes `Se fue la luz`, `Hay bajones`, `Confirmo`, `Ya llego?`.
- Comentarios por estado.
- Compartir reporte.
- Persistencia local y sincronizacion con Firebase Firestore.

## Falta para produccion

- Crear el proyecto Firebase y agregar `GoogleService-Info.plist`.
- Crear el app record en App Store Connect para `com.hayluz.app`.
- Push notifications.
- Iconos nativos generados con `flutter_launcher_icons`.
- Splash nativo.
