import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'theme.dart';

const _depot = 'msanghare9-bit/lfanews';

class InfoMiseAJour {
  const InfoMiseAJour(this.version, this.lien);
  final String version;
  final String lien;
}

List<int> _decouper(String v) {
  final chiffres = v.split('.').map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0).toList();
  while (chiffres.length < 3) {
    chiffres.add(0);
  }
  return chiffres;
}

bool _estPlusRecente(String distante, String locale) {
  final d = _decouper(distante);
  final l = _decouper(locale);
  for (var i = 0; i < 3; i++) {
    if (d[i] != l[i]) return d[i] > l[i];
  }
  return false;
}

/// Vérifie s'il existe une version plus récente sur GitHub. Renvoie null si
/// l'application est à jour, sans connexion, ou en cas d'erreur.
Future<InfoMiseAJour?> verifierMiseAJour() async {
  if (kIsWeb) return null;
  try {
    final actuelle = (await PackageInfo.fromPlatform()).version;
    final r = await http
        .get(
          Uri.parse('https://api.github.com/repos/$_depot/releases/latest'),
          headers: {'Accept': 'application/vnd.github+json'},
        )
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) return null;
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    final tag = (j['tag_name'] ?? '').toString().replaceFirst('v', '');
    final assets = (j['assets'] as List?) ?? [];
    if (tag.isEmpty || assets.isEmpty) return null;
    final apk = assets.firstWhere(
      (a) => (a['name'] ?? '').toString().endsWith('.apk'),
      orElse: () => null,
    );
    if (apk == null) return null;
    if (!_estPlusRecente(tag, actuelle)) return null;
    return InfoMiseAJour(tag, apk['browser_download_url'].toString());
  } catch (_) {
    return null;
  }
}

class BandeauMiseAJour extends StatefulWidget {
  const BandeauMiseAJour({super.key});

  @override
  State<BandeauMiseAJour> createState() => _BandeauMiseAJourState();
}

class _BandeauMiseAJourState extends State<BandeauMiseAJour> {
  late final Future<InfoMiseAJour?> _info = verifierMiseAJour();
  double? _progression;
  String? _erreur;

  /// Télécharge l'APK dans l'application, puis ouvre l'installation d'Android.
  /// En cas de problème, le lien s'ouvre dans le navigateur.
  Future<void> _installer(InfoMiseAJour info) async {
    setState(() {
      _progression = 0;
      _erreur = null;
    });
    try {
      final dossier = await getTemporaryDirectory();
      final fichier = File('${dossier.path}/LFANEWS-${info.version}.apk');
      final client = http.Client();
      final rep = await client.send(http.Request('GET', Uri.parse(info.lien)));
      if (rep.statusCode != 200) throw 'http ${rep.statusCode}';
      final total = rep.contentLength ?? 0;
      var recu = 0;
      final sortie = fichier.openWrite();
      await for (final bloc in rep.stream) {
        sortie.add(bloc);
        recu += bloc.length;
        if (total > 0 && mounted) setState(() => _progression = recu / total);
      }
      await sortie.close();
      client.close();
      if (mounted) setState(() => _progression = null);
      final r = await OpenFilex.open(fichier.path, type: 'application/vnd.android.package-archive');
      if (r.type != ResultType.done) throw r.message;
    } catch (_) {
      if (mounted) {
        setState(() {
          _progression = null;
          _erreur = 'Le téléchargement a échoué. Ouverture dans le navigateur…';
        });
      }
      await launchUrl(Uri.parse(info.lien), mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<InfoMiseAJour?>(
      future: _info,
      builder: (context, s) {
        final info = s.data;
        if (info == null) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 2, 16, 12),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(color: vert, borderRadius: BorderRadius.circular(14)),
          child: Row(
            children: [
              const Icon(Icons.system_update_alt, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Nouvelle version disponible (${info.version})',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
                    if (_progression != null) ...[
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: _progression == 0 ? null : _progression,
                        color: Colors.white,
                        backgroundColor: const Color(0x55FFFFFF),
                      ),
                    ] else
                      Text(_erreur ?? 'Touchez Installer : le téléchargement se fait ici.',
                          style: const TextStyle(color: Color(0xFFD6EDDD), fontSize: 12)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _progression != null ? null : () => _installer(info),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: vert,
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                child: Text(_progression != null ? 'En cours…' : 'Installer'),
              ),
            ],
          ),
        );
      },
    );
  }
}
