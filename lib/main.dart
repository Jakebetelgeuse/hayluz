import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

const dataRetention = Duration(days: 7);
const hayLuzDownloadUrl = 'https://apps.apple.com/app/id6771142331';
const termsAcceptedKey = 'hayluz_terms_accepted_v1';
const deviceUserKey = 'hayluz_device_user_id';
const blockedUsersKey = 'hayluz_blocked_users';
const moderationEmail = 'hello@betelgeusesystems.com';
const eulaText =
    'HayLuz permite reportes y comentarios comunitarios sobre el servicio '
    'electrico. No se tolera contenido abusivo, ofensivo, falso, ilegal, '
    'amenazante, discriminatorio, sexual, spam o datos personales de terceros. '
    'Puedes reportar contenido y bloquear usuarios desde cada publicacion. '
    'Revisaremos los reportes de moderacion en menos de 24 horas y podremos '
    'eliminar contenido o expulsar a usuarios que incumplan estas reglas.';
final panafixDownloadUrl =
    Uri.parse('https://apps.apple.com/search?term=Panafix');

void main() => runApp(const HayLuzApp());

class HayLuzApp extends StatelessWidget {
  const HayLuzApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'HayLuz',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0D6868)),
        scaffoldBackgroundColor: const Color(0xFFF7F3EA),
        useMaterial3: true,
      ),
      home: const HayLuzHome(),
    );
  }
}

enum PowerStatus { out, unstable, returned, unknown }

extension PowerStatusInfo on PowerStatus {
  String get label => switch (this) {
        PowerStatus.out => 'Sin luz',
        PowerStatus.unstable => 'Bajones',
        PowerStatus.returned => 'Con luz',
        PowerStatus.unknown => 'Sin datos',
      };

  Color get color => switch (this) {
        PowerStatus.out => const Color(0xFFC83E32),
        PowerStatus.unstable => const Color(0xFFD98220),
        PowerStatus.returned => const Color(0xFF1D8B69),
        PowerStatus.unknown => const Color(0xFF9AA7A5),
      };
}

class VenezuelaRegion {
  const VenezuelaRegion(
      this.name, this.code, this.x, this.y, this.cities, this.zones);

  final String name;
  final String code;
  final double x;
  final double y;
  final List<String> cities;
  final List<String> zones;
}

class StateSummary {
  const StateSummary(this.out, this.unstable, this.returned);

  final int out;
  final int unstable;
  final int returned;

  PowerStatus get status {
    if (out > 0) return PowerStatus.out;
    if (unstable > 0) return PowerStatus.unstable;
    if (returned > 0) return PowerStatus.returned;
    return PowerStatus.unknown;
  }
}

class PowerReport {
  PowerReport({
    required this.id,
    required this.state,
    required this.city,
    required this.zone,
    required this.status,
    required this.confirmations,
    required this.returnedConfirmations,
    required this.createdAt,
    required this.updatedAt,
    this.authorId = 'hayluz-demo',
  });

  final String id;
  final String state;
  final String city;
  final String zone;
  PowerStatus status;
  int confirmations;
  int returnedConfirmations;
  final DateTime createdAt;
  DateTime updatedAt;
  final String authorId;

  Map<String, dynamic> toFirestore() => {
        'id': id,
        'state': state,
        'city': city,
        'zone': zone,
        'sector': zone,
        'status': status.name,
        'confirmations': confirmations,
        'returned_confirmations': returnedConfirmations,
        'created_at': Timestamp.fromDate(createdAt),
        'updated_at': Timestamp.fromDate(updatedAt),
        'author_id': authorId,
      };

  factory PowerReport.fromFirestore(Map<String, dynamic> data) => PowerReport(
        id: data['id'] ?? '',
        state: data['state'] ?? 'Zulia',
        city: data['city'] ?? 'Sin ciudad',
        zone: data['zone'] ?? data['sector'] ?? 'Sin zona',
        status: PowerStatus.values.byName(data['status'] ?? 'unknown'),
        confirmations: data['confirmations'] ?? 0,
        returnedConfirmations: data['returned_confirmations'] ?? 0,
        createdAt: parseDate(data['created_at']),
        updatedAt: parseDate(data['updated_at']),
        authorId: data['author_id'] ?? 'hayluz-legacy',
      );
}

class ZoneComment {
  ZoneComment({
    required this.id,
    required this.state,
    required this.city,
    required this.zone,
    required this.text,
    required this.status,
    required this.createdAt,
    this.authorId = 'hayluz-demo',
  });

  final String id;
  final String state;
  final String city;
  final String zone;
  final String text;
  final PowerStatus status;
  final DateTime createdAt;
  final String authorId;

  Map<String, dynamic> toFirestore() => {
        'id': id,
        'state': state,
        'city': city,
        'zone': zone,
        'sector': zone,
        'text': text,
        'status': status.name,
        'created_at': Timestamp.fromDate(createdAt),
        'author_id': authorId,
      };

  factory ZoneComment.fromFirestore(Map<String, dynamic> data) => ZoneComment(
        id: data['id'] ?? '',
        state: data['state'] ?? 'Zulia',
        city: data['city'] ?? 'Sin ciudad',
        zone: data['zone'] ?? data['sector'] ?? 'Sin zona',
        text: data['text'] ?? '',
        status: PowerStatus.values.byName(data['status'] ?? 'unknown'),
        createdAt: parseDate(data['created_at']),
        authorId: data['author_id'] ?? 'hayluz-legacy',
      );
}

DateTime parseDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
  return DateTime.now();
}

const regions = [
  VenezuelaRegion(
      'Amazonas',
      'AMA',
      .48,
      .78,
      ['Puerto Ayacucho', 'San Fernando de Atabapo'],
      ['Centro', 'Cataniapo', 'Parhueña']),
  VenezuelaRegion(
      'Anzoategui',
      'ANZ',
      .70,
      .47,
      ['Barcelona', 'Puerto La Cruz', 'El Tigre', 'Anaco'],
      ['Lecheria', 'Boyaca', 'Guanire', 'Simon Rodriguez']),
  VenezuelaRegion(
      'Apure',
      'APU',
      .42,
      .66,
      ['San Fernando', 'Achaguas', 'Guasdualito'],
      ['Centro', 'Mantecal', 'Biruaca']),
  VenezuelaRegion(
      'Aragua',
      'ARA',
      .45,
      .38,
      ['Maracay', 'La Victoria', 'Cagua', 'Turmero'],
      ['Centro', 'El Limon', 'San Jacinto', 'La Morita']),
  VenezuelaRegion('Barinas', 'BAR', .33, .56, ['Barinas', 'Socopo', 'Sabaneta'],
      ['Alto Barinas', 'Centro', 'Los Pozones']),
  VenezuelaRegion(
      'Bolivar',
      'BOL',
      .67,
      .71,
      ['Ciudad Bolivar', 'Puerto Ordaz', 'San Felix', 'Upata'],
      ['Alta Vista', 'Unare', 'Vista al Sol', 'Centro']),
  VenezuelaRegion(
      'Carabobo',
      'CAR',
      .39,
      .37,
      ['Valencia', 'Naguanagua', 'Guacara', 'Puerto Cabello'],
      ['Prebo', 'La Isabelica', 'El Trigal', 'Centro']),
  VenezuelaRegion('Cojedes', 'COJ', .38, .46, ['San Carlos', 'Tinaquillo'],
      ['Centro', 'Las Vegas', 'Tinaco']),
  VenezuelaRegion('Delta Amacuro', 'DEL', .83, .52, ['Tucupita', 'Pedernales'],
      ['Centro', 'Casacoima', 'Cocuina']),
  VenezuelaRegion('Distrito Capital', 'DC', .49, .31, ['Caracas'],
      ['Catia', 'El Valle', 'Petare', 'Chacao', 'La Candelaria']),
  VenezuelaRegion('Falcon', 'FAL', .27, .25, ['Coro', 'Punto Fijo', 'Tucacas'],
      ['Centro', 'Judibana', 'La Vela', 'Caja de Agua']),
  VenezuelaRegion(
      'Guarico',
      'GUA',
      .48,
      .51,
      ['San Juan de los Morros', 'Calabozo', 'Valle de la Pascua'],
      ['Centro', 'Camoruco', 'Las Mercedes']),
  VenezuelaRegion(
      'Lara',
      'LAR',
      .29,
      .38,
      ['Barquisimeto', 'Carora', 'Cabudare'],
      ['Centro', 'Parroquia Union', 'El Ujano', 'La Mata']),
  VenezuelaRegion('Merida', 'MER', .25, .51, ['Merida', 'El Vigia', 'Tovar'],
      ['Centro', 'La Hechicera', 'Ejido', 'Los Curos']),
  VenezuelaRegion(
      'Miranda',
      'MIR',
      .53,
      .34,
      ['Los Teques', 'Guarenas', 'Guatire', 'Charallave'],
      ['Centro', 'Higuerote', 'Cua', 'Santa Teresa']),
  VenezuelaRegion(
      'Monagas',
      'MON',
      .76,
      .50,
      ['Maturin', 'Punta de Mata', 'Caripito'],
      ['Centro', 'Tipuro', 'La Pica', 'Las Cocuizas']),
  VenezuelaRegion(
      'Nueva Esparta',
      'NES',
      .72,
      .25,
      ['Porlamar', 'La Asuncion', 'Pampatar'],
      ['Centro', 'Maneiro', 'Juan Griego']),
  VenezuelaRegion('Portuguesa', 'POR', .33, .47,
      ['Acarigua', 'Guanare', 'Araure'], ['Centro', 'Agua Blanca', 'Turen']),
  VenezuelaRegion('Sucre', 'SUC', .83, .38, ['Cumana', 'Carupano', 'Guiria'],
      ['Centro', 'Brasil', 'Cascajal', 'Playa Grande']),
  VenezuelaRegion(
      'Tachira',
      'TAC',
      .18,
      .57,
      ['San Cristobal', 'Rubio', 'La Fria'],
      ['Centro', 'Barrio Obrero', 'Pueblo Nuevo', 'Tariba']),
  VenezuelaRegion('Trujillo', 'TRU', .25, .46, ['Trujillo', 'Valera', 'Boconó'],
      ['Centro', 'La Beatriz', 'Mendoza']),
  VenezuelaRegion(
      'Vargas',
      'VAR',
      .50,
      .27,
      ['La Guaira', 'Maiquetia', 'Catia La Mar'],
      ['Centro', 'Macuto', 'Caribe']),
  VenezuelaRegion(
      'Yaracuy',
      'YAR',
      .34,
      .38,
      ['San Felipe', 'Yaritagua', 'Chivacoa'],
      ['Centro', 'Independencia', 'Cocorote']),
  VenezuelaRegion('Zulia', 'ZUL', .12, .34, [
    'Maracaibo',
    'San Francisco',
    'Cabimas',
    'Ciudad Ojeda',
    'Machiques'
  ], [
    'La Limpia',
    '5 de Julio',
    'Sabaneta',
    'Bella Vista',
    'Amparo',
    'Los Haticos'
  ]),
];

class HayLuzHome extends StatefulWidget {
  const HayLuzHome({super.key});

  @override
  State<HayLuzHome> createState() => _HayLuzHomeState();
}

class _HayLuzHomeState extends State<HayLuzHome> {
  final cityController = TextEditingController();
  final zoneController = TextEditingController();
  final commentController = TextEditingController();
  final queryController = TextEditingController();
  var selectedState = 'Zulia';
  var selectedTab = 'todos';
  var syncLabel = 'Modo local';
  var firebaseReady = false;
  var termsAccepted = false;
  var userId = 'hayluz-local';
  Timer? timer;
  List<PowerReport> reports = [];
  List<ZoneComment> comments = [];
  Set<String> blockedAuthors = {};

  @override
  void initState() {
    super.initState();
    reports = seedReports();
    comments = seedComments();
    setupModerationPrefs();
    setupFirebase();
  }

  @override
  void dispose() {
    timer?.cancel();
    cityController.dispose();
    zoneController.dispose();
    commentController.dispose();
    queryController.dispose();
    super.dispose();
  }

  VenezuelaRegion get selectedRegion =>
      regions.firstWhere((region) => region.name == selectedState);

  int get activeCount =>
      reports.where((report) => report.status == PowerStatus.out).length;

  StateSummary summaryFor(String state) {
    final stateReports = reports.where((report) => report.state == state);
    return StateSummary(
      stateReports.where((report) => report.status == PowerStatus.out).length,
      stateReports
          .where((report) => report.status == PowerStatus.unstable)
          .length,
      stateReports
          .where((report) => report.status == PowerStatus.returned)
          .length,
    );
  }

  List<PowerReport> get selectedOutages => reports
      .where((report) =>
          report.state == selectedState && report.status == PowerStatus.out)
      .toList()
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  List<PowerReport> get filteredReports {
    final query = queryController.text.trim().toLowerCase();
    return reports.where((report) {
      if (blockedAuthors.contains(report.authorId)) return false;
      if (report.state != selectedState) return false;
      if (selectedTab == 'sin luz' && report.status != PowerStatus.out) {
        return false;
      }
      if (selectedTab == 'con luz' && report.status != PowerStatus.returned) {
        return false;
      }
      if (query.isEmpty) return true;
      return '${report.city} ${report.zone}'.toLowerCase().contains(query);
    }).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  List<ZoneComment> get visibleComments => comments
      .where((comment) =>
          comment.state == selectedState &&
          !blockedAuthors.contains(comment.authorId))
      .toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  Future<void> setupModerationPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUserId = prefs.getString(deviceUserKey);
    final nextUserId = savedUserId ??
        'hayluz-${DateTime.now().microsecondsSinceEpoch.toString()}';
    if (savedUserId == null) {
      await prefs.setString(deviceUserKey, nextUserId);
    }
    if (!mounted) return;
    setState(() {
      userId = nextUserId;
      termsAccepted = prefs.getBool(termsAcceptedKey) ?? false;
      blockedAuthors = (prefs.getStringList(blockedUsersKey) ?? []).toSet();
    });
    if (!termsAccepted) {
      WidgetsBinding.instance.addPostFrameCallback((_) => showTermsDialog());
    }
  }

  Future<void> setupFirebase() async {
    try {
      await Firebase.initializeApp();
      firebaseReady = true;
      syncLabel = 'En vivo';
      await syncFromFirebase();
      timer = Timer.periodic(const Duration(seconds: 35), (_) {
        syncFromFirebase();
        cleanOldData();
      });
      if (mounted) setState(() {});
    } catch (_) {
      firebaseReady = false;
      syncLabel = 'Modo local';
      if (mounted) setState(() {});
    }
  }

  Future<void> syncFromFirebase() async {
    if (!firebaseReady) return;
    final cutoff = Timestamp.fromDate(DateTime.now().subtract(dataRetention));
    final reportSnap = await FirebaseFirestore.instance
        .collection('reports')
        .where('updated_at', isGreaterThanOrEqualTo: cutoff)
        .orderBy('updated_at', descending: true)
        .limit(300)
        .get();
    final commentSnap = await FirebaseFirestore.instance
        .collection('comments')
        .where('created_at', isGreaterThanOrEqualTo: cutoff)
        .orderBy('created_at', descending: true)
        .limit(300)
        .get();
    if (!mounted) return;
    setState(() {
      reports = reportSnap.docs
          .map((doc) => PowerReport.fromFirestore(doc.data()))
          .toList();
      comments = commentSnap.docs
          .map((doc) => ZoneComment.fromFirestore(doc.data()))
          .toList();
      if (reports.isEmpty) reports = seedReports();
      if (comments.isEmpty) comments = seedComments();
    });
  }

  Future<void> cleanOldData() async {
    if (!firebaseReady) return;
    final cutoff = Timestamp.fromDate(DateTime.now().subtract(dataRetention));
    for (final collection in ['reports', 'comments']) {
      final snap = await FirebaseFirestore.instance
          .collection(collection)
          .where(collection == 'reports' ? 'updated_at' : 'created_at',
              isLessThan: cutoff)
          .limit(100)
          .get();
      final batch = FirebaseFirestore.instance.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    }
  }

  Future<void> saveReport(PowerReport report) async {
    if (!firebaseReady) return;
    await FirebaseFirestore.instance
        .collection('reports')
        .doc(report.id)
        .set(report.toFirestore());
  }

  Future<void> saveComment(ZoneComment comment) async {
    if (!firebaseReady) return;
    await FirebaseFirestore.instance
        .collection('comments')
        .doc(comment.id)
        .set(comment.toFirestore());
  }

  Future<bool> ensureTermsAccepted() async {
    if (termsAccepted) return true;
    await showTermsDialog();
    return termsAccepted;
  }

  Future<void> showTermsDialog() async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Reglas de la comunidad'),
        content: const SingleChildScrollView(child: Text(eulaText)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Ahora no'),
          ),
          FilledButton(
            onPressed: () async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setBool(termsAcceptedKey, true);
              if (mounted) setState(() => termsAccepted = true);
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Acepto'),
          ),
        ],
      ),
    );
  }

  Future<void> saveModerationReport({
    required String contentType,
    required String contentId,
    required String authorId,
    required String reason,
  }) async {
    if (!firebaseReady) return;
    await FirebaseFirestore.instance.collection('moderation_reports').add({
      'content_type': contentType,
      'content_id': contentId,
      'author_id': authorId,
      'reason': reason,
      'reporter_id': userId,
      'contact': moderationEmail,
      'created_at': Timestamp.fromDate(DateTime.now()),
      'status': 'open',
    });
  }

  Future<void> flagContent({
    required String contentType,
    required String contentId,
    required String authorId,
    required VoidCallback removeLocal,
  }) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reportar contenido'),
        content: const Text(
          'Reporta contenido ofensivo, abusivo, falso, spam o con datos '
          'personales. Lo ocultaremos para ti y el equipo lo revisara.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'Contenido objetable'),
            child: const Text('Reportar'),
          ),
        ],
      ),
    );
    if (reason == null) return;
    removeLocal();
    await saveModerationReport(
      contentType: contentType,
      contentId: contentId,
      authorId: authorId,
      reason: reason,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Reporte enviado para revision.')),
    );
  }

  Future<void> blockAuthor(String authorId) async {
    if (authorId == userId) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No puedes bloquear tu propio usuario.')),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bloquear usuario'),
        content: const Text(
          'Ocultaremos los reportes y comentarios de este usuario en tu app.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Bloquear'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final prefs = await SharedPreferences.getInstance();
    setState(() => blockedAuthors.add(authorId));
    await prefs.setStringList(blockedUsersKey, blockedAuthors.toList());
  }

  void selectState(String state) {
    setState(() {
      selectedState = state;
      queryController.clear();
    });
  }

  void useCity(String city) => setState(() => cityController.text = city);

  void useZone(String zone) => setState(() => zoneController.text = zone);

  Future<void> createReport(PowerStatus status) async {
    if (!await ensureTermsAccepted()) return;
    final city = cityController.text.trim();
    final zone = zoneController.text.trim();
    if (city.isEmpty || zone.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pon ciudad y zona primero.')),
      );
      return;
    }
    final now = DateTime.now();
    final report = PowerReport(
      id: now.microsecondsSinceEpoch.toString(),
      state: selectedState,
      city: city,
      zone: zone,
      status: status,
      confirmations: 1,
      returnedConfirmations: 0,
      createdAt: now,
      updatedAt: now,
      authorId: userId,
    );
    final comment = ZoneComment(
      id: '${report.id}-comment',
      state: selectedState,
      city: city,
      zone: zone,
      text: status == PowerStatus.unstable
          ? 'Hay bajones en $zone, $city.'
          : '$zone sin luz en $city.',
      status: status,
      createdAt: now,
      authorId: userId,
    );
    setState(() {
      reports.insert(0, report);
      comments.insert(0, comment);
      cityController.clear();
      zoneController.clear();
    });
    await saveReport(report);
    await saveComment(comment);
  }

  Future<void> confirmReport(PowerReport report) async {
    if (!await ensureTermsAccepted()) return;
    setState(() {
      report.confirmations += 1;
      report.updatedAt = DateTime.now();
    });
    await saveReport(report);
  }

  Future<void> markReturned(PowerReport report) async {
    if (!await ensureTermsAccepted()) return;
    final comment = ZoneComment(
      id: '${DateTime.now().microsecondsSinceEpoch}-returned',
      state: report.state,
      city: report.city,
      zone: report.zone,
      text: 'Llego la luz en ${report.zone}, ${report.city}.',
      status: PowerStatus.returned,
      createdAt: DateTime.now(),
      authorId: userId,
    );
    setState(() {
      report.status = PowerStatus.returned;
      report.returnedConfirmations += 1;
      report.updatedAt = DateTime.now();
      comments.insert(0, comment);
    });
    await saveReport(report);
    await saveComment(comment);
  }

  Future<void> addComment() async {
    if (!await ensureTermsAccepted()) return;
    final text = commentController.text.trim();
    if (text.isEmpty) return;
    final comment = ZoneComment(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      state: selectedState,
      city: cityController.text.trim().isEmpty
          ? 'Sin ciudad'
          : cityController.text.trim(),
      zone: zoneController.text.trim().isEmpty
          ? selectedState
          : zoneController.text.trim(),
      text: text,
      status: inferStatus(text),
      createdAt: DateTime.now(),
      authorId: userId,
    );
    setState(() {
      comments.insert(0, comment);
      commentController.clear();
    });
    await saveComment(comment);
  }

  PowerStatus inferStatus(String text) {
    final value = text.toLowerCase();
    if (value.contains('llego') ||
        value.contains('volvio') ||
        value.contains('hay luz')) {
      return PowerStatus.returned;
    }
    if (value.contains('bajon') || value.contains('parpade')) {
      return PowerStatus.unstable;
    }
    if (value.contains('sin luz') || value.contains('se fue')) {
      return PowerStatus.out;
    }
    return PowerStatus.unknown;
  }

  Future<void> removeReport(PowerReport report) async {
    setState(() => reports.remove(report));
    if (!firebaseReady) return;
    await FirebaseFirestore.instance
        .collection('reports')
        .doc(report.id)
        .delete();
  }

  Future<void> removeComment(ZoneComment comment) async {
    setState(() => comments.remove(comment));
    if (!firebaseReady) return;
    await FirebaseFirestore.instance
        .collection('comments')
        .doc(comment.id)
        .delete();
  }

  Future<void> clearComments() async {
    final current = visibleComments;
    setState(
        () => comments.removeWhere((comment) => current.contains(comment)));
    if (!firebaseReady) return;
    final batch = FirebaseFirestore.instance.batch();
    for (final comment in current) {
      batch.delete(
          FirebaseFirestore.instance.collection('comments').doc(comment.id));
    }
    await batch.commit();
  }

  Rect? shareOrigin() {
    final box = context.findRenderObject();
    if (box is! RenderBox) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  String shareText() {
    final summary = summaryFor(selectedState);
    if (summary.out == 0) {
      return 'HayLuz en $selectedState: no hay reportes activos. Confirma tu zona: $hayLuzDownloadUrl';
    }
    return 'HayLuz en $selectedState: ${summary.out} zonas sin luz. Confirma tu zona: $hayLuzDownloadUrl';
  }

  Future<void> shareState() async {
    final image = await createShareImage();
    try {
      if (image != null) {
        await Share.shareXFiles(
          [image],
          text: shareText(),
          subject: 'HayLuz - $selectedState',
          sharePositionOrigin: shareOrigin(),
        );
      } else {
        await Share.share(shareText(), sharePositionOrigin: shareOrigin());
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: shareText()));
    }
  }

  Future<XFile?> createShareImage() async {
    try {
      const width = 1080;
      const height = 1920;
      final summary = summaryFor(selectedState);
      final outage = selectedOutages.isEmpty ? null : selectedOutages.first;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        Paint()..color = Colors.black,
      );

      final iconData = await rootBundle.load('assets/icon.png');
      final codec = await ui.instantiateImageCodec(
        iconData.buffer.asUint8List(),
        targetWidth: 210,
        targetHeight: 210,
      );
      final frame = await codec.getNextFrame();
      canvas.drawImage(frame.image, const Offset(435, 150), Paint());

      void text(
        String value,
        double y,
        double size,
        Color color, {
        FontWeight weight = FontWeight.w900,
        int maxLines = 2,
      }) {
        final painter = TextPainter(
          text: TextSpan(
            text: value,
            style: TextStyle(
              color: color,
              fontSize: size,
              fontWeight: weight,
              height: 1.05,
            ),
          ),
          maxLines: maxLines,
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: 900);
        painter.paint(canvas, Offset(540 - painter.width / 2, y));
      }

      final hasOutage = summary.out > 0;
      final main = hasOutage ? 'SIN LUZ' : 'HAY LUZ';
      final color =
          hasOutage ? const Color(0xFFC83E32) : const Color(0xFF1D8B69);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(110, 650, 860, 360),
          const Radius.circular(46),
        ),
        Paint()..color = color,
      );

      text('HayLuz', 400, 70, Colors.white);
      text(selectedState.toUpperCase(), 560, 50, const Color(0xFFFFD12F));
      text(main, 740, 120, Colors.white);
      text(
        hasOutage ? '${summary.out} zonas reportadas' : 'Sin reportes activos',
        910,
        42,
        Colors.white,
        weight: FontWeight.w800,
      );
      text(
          outage == null ? 'Reporta tu zona' : '${outage.zone}, ${outage.city}',
          1190,
          58,
          Colors.white);
      text('Confirma en la app', 1340, 44, const Color(0xFFFFD12F));
      text('Mapa comunitario de apagones', 1630, 34, Colors.white70,
          weight: FontWeight.w700);
      text(hayLuzDownloadUrl, 1715, 30, Colors.white60,
          weight: FontWeight.w700, maxLines: 1);

      final image = await recorder.endRecording().toImage(width, height);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/hayluz-$selectedState.png');
      await file.writeAsBytes(data!.buffer.asUint8List(), flush: true);
      return XFile(file.path, mimeType: 'image/png');
    } catch (_) {
      return null;
    }
  }

  void showGuide() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Guia rapida'),
        content: const Text(
          '1. Elige tu estado.\n'
          '2. Escribe ciudad y zona.\n'
          '3. Toca "Se fue" o "Bajones".\n'
          '4. Cuando vuelva, toca "Ya llego".\n\n'
          'Los datos se limpian despues de 7 dias.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  Future<void> openPanafix() async {
    final opened = await launchUrl(panafixDownloadUrl,
        mode: LaunchMode.externalApplication);
    if (!opened) {
      await Share.share(panafixDownloadUrl.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = summaryFor(selectedState);
    return Scaffold(
      appBar: AppBar(
        title: const Text('HayLuz'),
        actions: [
          IconButton(
            tooltip: 'Terminos',
            onPressed: showTermsDialog,
            icon: const Icon(Icons.policy_outlined),
          ),
          IconButton(
            tooltip: 'Guia',
            onPressed: showGuide,
            icon: const Icon(Icons.help_outline),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: Text(syncLabel,
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          HeaderCard(
            state: selectedState,
            summary: summary,
            activeCount: activeCount,
            onShare: shareState,
          ),
          const SizedBox(height: 12),
          CommunitySafetyCard(onTerms: showTermsDialog),
          const SizedBox(height: 12),
          MapCard(
            selectedState: selectedState,
            statusForState: (state) => summaryFor(state).status,
            onSelect: selectState,
          ),
          const SizedBox(height: 12),
          StateOutagesCard(
            state: selectedState,
            reports: selectedOutages,
            onTap: (report) {
              cityController.text = report.city;
              zoneController.text = report.zone;
            },
          ),
          const SizedBox(height: 12),
          ReportFormCard(
            state: selectedState,
            region: selectedRegion,
            cityController: cityController,
            zoneController: zoneController,
            onCity: useCity,
            onZone: useZone,
            onOut: () => createReport(PowerStatus.out),
            onUnstable: () => createReport(PowerStatus.unstable),
          ),
          const SizedBox(height: 12),
          CommentsFormCard(
            state: selectedState,
            controller: commentController,
            onQuick: (text) {
              commentController.text = text;
              addComment();
            },
            onPost: addComment,
          ),
          const SizedBox(height: 12),
          PanafixCard(onTap: openPanafix),
          const SizedBox(height: 16),
          Tabs(
            selected: selectedTab,
            onChange: (tab) => setState(() => selectedTab = tab),
          ),
          const SizedBox(height: 10),
          AppField(
            controller: queryController,
            hint: 'Buscar zona en $selectedState',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          for (final report in filteredReports) ...[
            ReportCard(
              report: report,
              onConfirm: () => confirmReport(report),
              onReturned: () => markReturned(report),
              onDelete: () => removeReport(report),
              onFlag: () => flagContent(
                contentType: 'report',
                contentId: report.id,
                authorId: report.authorId,
                removeLocal: () => setState(() => reports.remove(report)),
              ),
              onBlock: () => blockAuthor(report.authorId),
            ),
            const SizedBox(height: 10),
          ],
          if (filteredReports.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('No hay reportes en este filtro.'),
              ),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text('Comentarios de $selectedState',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w900)),
              ),
              TextButton.icon(
                onPressed: visibleComments.isEmpty ? null : clearComments,
                icon: const Icon(Icons.delete_sweep),
                label: const Text('Borrar'),
              ),
            ],
          ),
          for (final comment in visibleComments) ...[
            CommentCard(
              comment: comment,
              onDelete: () => removeComment(comment),
              onFlag: () => flagContent(
                contentType: 'comment',
                contentId: comment.id,
                authorId: comment.authorId,
                removeLocal: () => setState(() => comments.remove(comment)),
              ),
              onBlock: () => blockAuthor(comment.authorId),
            ),
            const SizedBox(height: 8),
          ],
          if (visibleComments.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: Text('Todavia no hay comentarios.')),
            ),
        ],
      ),
    );
  }
}

class CommunitySafetyCard extends StatelessWidget {
  const CommunitySafetyCard({required this.onTerms, super.key});

  final VoidCallback onTerms;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.verified_user_outlined, color: Color(0xFF0D6868)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Seguridad de la comunidad',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'No toleramos contenido abusivo. Acepta las reglas antes de '
            'publicar; usa el menu de cada reporte o comentario para reportar '
            'contenido y bloquear usuarios.',
            style: TextStyle(
              color: Color(0xFF526265),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onTerms,
              icon: const Icon(Icons.article_outlined),
              label: const Text('Ver reglas y EULA'),
            ),
          ),
        ],
      ),
    );
  }
}

class HeaderCard extends StatelessWidget {
  const HeaderCard({
    required this.state,
    required this.summary,
    required this.activeCount,
    required this.onShare,
    super.key,
  });

  final String state;
  final StateSummary summary;
  final int activeCount;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Image.asset('assets/icon.png', fit: BoxFit.cover),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('HayLuz',
                    style:
                        TextStyle(fontSize: 34, fontWeight: FontWeight.w900)),
              ),
              StatusPill(status: summary.status),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            summary.out == 0
                ? 'Sin reportes activos en $state.'
                : '${summary.out} zonas sin luz en $state.',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          Text(
            '$activeCount zonas sin luz en Venezuela ahora.',
            style: const TextStyle(
                color: Color(0xFF526265), fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 14),
          AppButton(
            label: 'Compartir por WhatsApp',
            color: const Color(0xFF25D366),
            onTap: onShare,
          ),
        ],
      ),
    );
  }
}

class MapCard extends StatelessWidget {
  const MapCard({
    required this.selectedState,
    required this.statusForState,
    required this.onSelect,
    super.key,
  });

  final String selectedState;
  final PowerStatus Function(String state) statusForState;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Mapa de Venezuela',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          SizedBox(
            height: 265,
            child: LayoutBuilder(
              builder: (context, constraints) => Stack(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F2EF),
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  Positioned.fill(child: CustomPaint(painter: MapPainter())),
                  for (final region in regions)
                    Positioned(
                      left: constraints.maxWidth * region.x -
                          (selectedState == region.name ? 22 : 16),
                      top: constraints.maxHeight * region.y -
                          (selectedState == region.name ? 22 : 16),
                      child: GestureDetector(
                        onTap: () => onSelect(region.name),
                        child: Container(
                          width: selectedState == region.name ? 44 : 32,
                          height: selectedState == region.name ? 44 : 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: statusForState(region.name).color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: selectedState == region.name
                                  ? Colors.black
                                  : Colors.white,
                              width: selectedState == region.name ? 4 : 2,
                            ),
                          ),
                          child: Text(region.code,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w900)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: PowerStatus.values
                .map((status) => LegendDot(status: status))
                .toList(),
          ),
        ],
      ),
    );
  }
}

class MapPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFFD7E4DC);
    canvas.save();
    canvas.translate(size.width * .48, size.height * .45);
    canvas.rotate(-0.14);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset.zero,
          width: size.width * .86,
          height: size.height * .56,
        ),
        const Radius.circular(90),
      ),
      paint,
    );
    canvas.restore();
    canvas.save();
    canvas.translate(size.width * .58, size.height * .72);
    canvas.rotate(.25);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset.zero,
          width: size.width * .42,
          height: size.height * .38,
        ),
        const Radius.circular(90),
      ),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class StateOutagesCard extends StatelessWidget {
  const StateOutagesCard({
    required this.state,
    required this.reports,
    required this.onTap,
    super.key,
  });

  final String state;
  final List<PowerReport> reports;
  final ValueChanged<PowerReport> onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Donde no hay luz en $state',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w900)),
              ),
              Badge('${reports.length}'),
            ],
          ),
          const SizedBox(height: 8),
          if (reports.isEmpty)
            const Text('No hay zonas sin luz reportadas ahora.',
                style: TextStyle(
                    color: Color(0xFF526265), fontWeight: FontWeight.w700))
          else
            for (final report in reports.take(6))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                onTap: () => onTap(report),
                leading: const Icon(Icons.flash_on, color: Color(0xFFC83E32)),
                title: Text(report.zone,
                    style: const TextStyle(fontWeight: FontWeight.w900)),
                subtitle:
                    Text('${report.city} - ${relative(report.createdAt)}'),
                trailing: Badge('${report.confirmations}'),
              ),
        ],
      ),
    );
  }
}

class ReportFormCard extends StatelessWidget {
  const ReportFormCard({
    required this.state,
    required this.region,
    required this.cityController,
    required this.zoneController,
    required this.onCity,
    required this.onZone,
    required this.onOut,
    required this.onUnstable,
    super.key,
  });

  final String state;
  final VenezuelaRegion region;
  final TextEditingController cityController;
  final TextEditingController zoneController;
  final ValueChanged<String> onCity;
  final ValueChanged<String> onZone;
  final VoidCallback onOut;
  final VoidCallback onUnstable;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Reportar en $state',
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          AppField(controller: cityController, hint: 'Ciudad o municipio'),
          const SizedBox(height: 8),
          SuggestionRow(items: region.cities, onTap: onCity),
          const SizedBox(height: 10),
          AppField(controller: zoneController, hint: 'Zona, barrio o sector'),
          const SizedBox(height: 8),
          SuggestionRow(items: region.zones, onTap: onZone),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: 'Se fue',
                  color: const Color(0xFFC83E32),
                  onTap: onOut,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppButton(
                  label: 'Bajones',
                  color: const Color(0xFFD98220),
                  onTap: onUnstable,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class CommentsFormCard extends StatelessWidget {
  const CommentsFormCard({
    required this.state,
    required this.controller,
    required this.onQuick,
    required this.onPost,
    super.key,
  });

  final String state;
  final TextEditingController controller;
  final ValueChanged<String> onQuick;
  final VoidCallback onPost;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Comentario rapido',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(
                label: Text('$state sin luz'),
                onPressed: () => onQuick('$state sin luz'),
              ),
              ActionChip(
                label: Text('Llego la luz en $state'),
                onPressed: () => onQuick('Llego la luz en $state'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          AppField(
            controller: controller,
            hint: 'Ej. Bael sin luz',
            minLines: 3,
          ),
          const SizedBox(height: 10),
          AppButton(
            label: 'Publicar',
            color: const Color(0xFF0D6868),
            onTap: onPost,
          ),
        ],
      ),
    );
  }
}

class PanafixCard extends StatelessWidget {
  const PanafixCard({required this.onTap, super.key});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Row(
        children: [
          SizedBox(
            width: 54,
            height: 54,
            child: Image.asset('assets/panafix-logo.png'),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Publicidad',
                    style: TextStyle(
                        color: Color(0xFFC83E32),
                        fontSize: 12,
                        fontWeight: FontWeight.w900)),
                Text('Descarga Panafix',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              ],
            ),
          ),
          IconButton(
            onPressed: onTap,
            icon: const Icon(Icons.open_in_new, color: Color(0xFFC83E32)),
          ),
        ],
      ),
    );
  }
}

class Tabs extends StatelessWidget {
  const Tabs({required this.selected, required this.onChange, super.key});

  final String selected;
  final ValueChanged<String> onChange;

  @override
  Widget build(BuildContext context) {
    const tabs = ['todos', 'sin luz', 'con luz'];
    return Row(
      children: [
        for (final tab in tabs) ...[
          Expanded(
            child: TextButton(
              onPressed: () => onChange(tab),
              style: TextButton.styleFrom(
                backgroundColor: selected == tab
                    ? const Color(0xFF0D6868)
                    : const Color(0xFFEDE4D5),
                foregroundColor:
                    selected == tab ? Colors.white : const Color(0xFF526265),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(tab,
                  style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
          ),
          if (tab != tabs.last) const SizedBox(width: 8),
        ],
      ],
    );
  }
}

class ReportCard extends StatelessWidget {
  const ReportCard({
    required this.report,
    required this.onConfirm,
    required this.onReturned,
    required this.onDelete,
    required this.onFlag,
    required this.onBlock,
    super.key,
  });

  final PowerReport report;
  final VoidCallback onConfirm;
  final VoidCallback onReturned;
  final VoidCallback onDelete;
  final VoidCallback onFlag;
  final VoidCallback onBlock;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusPill(status: report.status),
              const Spacer(),
              IconButton(
                tooltip: 'Borrar',
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline),
              ),
              PopupMenuButton<String>(
                tooltip: 'Moderacion',
                onSelected: (value) {
                  if (value == 'flag') onFlag();
                  if (value == 'block') onBlock();
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: 'flag',
                    child: Text('Reportar contenido'),
                  ),
                  PopupMenuItem(
                    value: 'block',
                    child: Text('Bloquear usuario'),
                  ),
                ],
              ),
            ],
          ),
          Text(report.zone,
              style:
                  const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          Text('${report.city}, ${report.state}',
              style: const TextStyle(
                  color: Color(0xFF526265), fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              Badge('${report.confirmations} confirmaron'),
              if (report.status == PowerStatus.out)
                Badge(relative(report.createdAt)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SoftButton(label: 'Confirmo', onTap: onConfirm),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppButton(
                  label: 'Ya llego',
                  color: const Color(0xFF1D8B69),
                  onTap: onReturned,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class CommentCard extends StatelessWidget {
  const CommentCard({
    required this.comment,
    required this.onDelete,
    required this.onFlag,
    required this.onBlock,
    super.key,
  });

  final ZoneComment comment;
  final VoidCallback onDelete;
  final VoidCallback onFlag;
  final VoidCallback onBlock;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Row(
        children: [
          Icon(Icons.chat_bubble_outline, color: comment.status.color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(comment.text,
                    style: const TextStyle(fontWeight: FontWeight.w900)),
                Text('${comment.city} - ${relative(comment.createdAt)}',
                    style: const TextStyle(
                        color: Color(0xFF526265),
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Borrar',
            onPressed: onDelete,
            icon: const Icon(Icons.close),
          ),
          PopupMenuButton<String>(
            tooltip: 'Moderacion',
            onSelected: (value) {
              if (value == 'flag') onFlag();
              if (value == 'block') onBlock();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'flag',
                child: Text('Reportar'),
              ),
              PopupMenuItem(
                value: 'block',
                child: Text('Bloquear'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class SuggestionRow extends StatelessWidget {
  const SuggestionRow({required this.items, required this.onTap, super.key});

  final List<String> items;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemBuilder: (context, index) => ActionChip(
          label: Text(items[index]),
          onPressed: () => onTap(items[index]),
        ),
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemCount: items.length,
      ),
    );
  }
}

class AppCard extends StatelessWidget {
  const AppCard({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.black.withValues(alpha: .08)),
      ),
      child: child,
    );
  }
}

class AppField extends StatelessWidget {
  const AppField({
    required this.controller,
    required this.hint,
    this.minLines = 1,
    this.onChanged,
    super.key,
  });

  final TextEditingController controller;
  final String hint;
  final int minLines;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      minLines: minLines,
      maxLines: minLines == 1 ? 1 : 4,
      onChanged: onChanged,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(
        hintText: hint,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.black.withValues(alpha: .14)),
        ),
      ),
      style: const TextStyle(fontWeight: FontWeight.w700),
    );
  }
}

class AppButton extends StatelessWidget {
  const AppButton({
    required this.label,
    required this.color,
    required this.onTap,
    super.key,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 50,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Text(label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w900)),
      ),
    );
  }
}

class SoftButton extends StatelessWidget {
  const SoftButton({required this.label, required this.onTap, super.key});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 50,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          backgroundColor: const Color(0xFFE8F1EF),
          foregroundColor: const Color(0xFF0D6868),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w900)),
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({required this.status, super.key});

  final PowerStatus status;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: status.color.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        status.label,
        style: TextStyle(
            color: status.color, fontSize: 12, fontWeight: FontWeight.w900),
      ),
    );
  }
}

class LegendDot extends StatelessWidget {
  const LegendDot({required this.status, super.key});

  final PowerStatus status;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration:
              BoxDecoration(color: status.color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(status.label,
            style: const TextStyle(
                color: Color(0xFF526265),
                fontSize: 12,
                fontWeight: FontWeight.w800)),
      ],
    );
  }
}

class Badge extends StatelessWidget {
  const Badge(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F1EF),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text,
          style: const TextStyle(
              color: Color(0xFF0D6868),
              fontSize: 12,
              fontWeight: FontWeight.w900)),
    );
  }
}

String relative(DateTime date) {
  final diff = DateTime.now().difference(date);
  if (diff.inMinutes < 1) return 'ahora';
  if (diff.inHours < 1) return '${diff.inMinutes} min';
  if (diff.inDays < 1) return '${diff.inHours} h';
  return '${diff.inDays} d';
}

List<PowerReport> seedReports() {
  final now = DateTime.now();
  return [
    PowerReport(
      id: 'demo-zulia',
      state: 'Zulia',
      city: 'Maracaibo',
      zone: 'La Limpia',
      status: PowerStatus.out,
      confirmations: 8,
      returnedConfirmations: 0,
      createdAt: now.subtract(const Duration(hours: 2)),
      updatedAt: now.subtract(const Duration(minutes: 15)),
    ),
    PowerReport(
      id: 'demo-carabobo',
      state: 'Carabobo',
      city: 'Valencia',
      zone: 'El Trigal',
      status: PowerStatus.unstable,
      confirmations: 4,
      returnedConfirmations: 0,
      createdAt: now.subtract(const Duration(hours: 1)),
      updatedAt: now.subtract(const Duration(minutes: 25)),
    ),
    PowerReport(
      id: 'demo-miranda',
      state: 'Miranda',
      city: 'Guatire',
      zone: 'Centro',
      status: PowerStatus.returned,
      confirmations: 6,
      returnedConfirmations: 2,
      createdAt: now.subtract(const Duration(hours: 4)),
      updatedAt: now.subtract(const Duration(minutes: 50)),
    ),
  ];
}

List<ZoneComment> seedComments() {
  final now = DateTime.now();
  return [
    ZoneComment(
      id: 'comment-1',
      state: 'Zulia',
      city: 'Maracaibo',
      zone: 'La Limpia',
      text: 'La Limpia sin luz.',
      status: PowerStatus.out,
      createdAt: now.subtract(const Duration(minutes: 30)),
    ),
    ZoneComment(
      id: 'comment-2',
      state: 'Carabobo',
      city: 'Valencia',
      zone: 'El Trigal',
      text: 'Bajones en El Trigal.',
      status: PowerStatus.unstable,
      createdAt: now.subtract(const Duration(minutes: 45)),
    ),
  ];
}
