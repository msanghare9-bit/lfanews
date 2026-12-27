import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../app.dart';
import '../direct_service.dart';
import '../images.dart';
import '../modeles.dart';
import '../session.dart';
import '../stats.dart';
import '../theme.dart';
import '../widgets.dart';
import 'article.dart';
import 'videos.dart';

class PageDirect extends StatefulWidget {
  const PageDirect({super.key, required this.directId, this.articleId});
  final String directId;
  final String? articleId;

  @override
  State<PageDirect> createState() => _PageDirectState();
}

class _PageDirectState extends State<PageDirect> {
  String get directId => widget.directId;
  String? get articleId => widget.articleId;

  @override
  void initState() {
    super.initState();
    compterVueDirect(directId);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Editeur?>(
      valueListenable: Session.instance.editeur,
      builder: (context, ed, _) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: directs.doc(directId).snapshots(),
        builder: (context, s) {
          if (!s.hasData) {
            return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
          }
          if (!s.data!.exists) {
            return Scaffold(appBar: AppBar(), body: messageVide('Ce direct n’existe plus.'));
          }
          final d = Direct.fromDoc(s.data!);
          final equipe = ed != null && d.enCours;
          return Scaffold(
            appBar: AppBar(
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (d.enCours) ...[
                    const Icon(Icons.circle, size: 10, color: rougeDirect),
                    const SizedBox(width: 6),
                  ],
                  Text(d.enCours ? 'En direct' : 'Fil en direct',
                      style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
                ],
              ),
              actions: [
                if (ed != null && ed.peutDirect && (ed.estAdmin || d.auteurId == ed.uid) && d.enCours) ...[
                  IconButton(
                    tooltip: 'Lien du live YouTube',
                    icon: const Icon(Icons.live_tv),
                    onPressed: () => _lienYoutube(context, d),
                  ),
                  IconButton(
                    tooltip: 'Supprimer ce direct',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _supprimer(context, d),
                  ),
                  TextButton(onPressed: () => _terminer(context, ed, d), style: TextButton.styleFrom(foregroundColor: Colors.white), child: const Text('Terminer')),
                ],
                if (ed != null && ed.estAdmin && !d.enCours)
                  IconButton(
                    tooltip: 'Supprimer ce direct',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _supprimerArchive(context, d),
                  ),
              ],
            ),
            body: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: Text(d.titre, style: titre(26)),
                ),
                if (d.reporter.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                    child: Text('Reporter : ${d.reporter}', style: const TextStyle(fontSize: 14, color: gris)),
                  ),
                if (d.youtube.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: LecteurVideo(
                      key: ValueKey(d.youtube),
                      idVideo: d.youtube,
                      surimpression: d.estMatch ? _ScoreSurVideo(directId: d.id, depart: d) : null,
                      annonce: d.enCours ? _Annonce(directId: d.id, surVideo: true) : null,
                    ),
                  ),
                if (d.estMatch && (d.youtube.isEmpty || equipe)) _Score(direct: d, modifiable: equipe),
                if (d.enCours && d.youtube.isEmpty) _Annonce(directId: d.id, surVideo: false),
                if (ed != null)
                  StreamBuilder<Stat>(
                    stream: suivreStat('direct_${d.id}'),
                    builder: (context, sv) {
                      final n = sv.data?.vues ?? 0;
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                        child: Row(
                          children: [
                            const Icon(Icons.visibility_outlined, size: 16, color: gris),
                            const SizedBox(width: 5),
                            Text('$n personne${n > 1 ? 's ont' : ' a'} suivi ce direct (rédaction seulement)',
                                style: const TextStyle(fontSize: 13, color: gris)),
                          ],
                        ),
                      );
                    },
                  ),
                if (equipe) _Composer(editeur: ed, direct: d),
                _Fil(directId: d.id, editeur: ed, match: d.estMatch),
                if (articleId != null) Reactions(id: articleId!, equipe: ed != null),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _lienYoutube(BuildContext context, Direct d) async {
    final c = TextEditingController(text: d.youtube.isEmpty ? '' : 'https://youtu.be/${d.youtube}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (x) => AlertDialog(
        title: const Text('Live YouTube'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: c,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(hintText: 'Collez le lien du live'),
            ),
            const SizedBox(height: 8),
            const Text('Laissez vide pour retirer la vidéo.', style: TextStyle(fontSize: 12, color: gris)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(x, true), child: const Text('Enregistrer')),
        ],
      ),
    );
    if (ok != true) return;
    final texte = c.text.trim();
    final id = texte.isEmpty ? '' : idYoutube(texte);
    if (id == null) {
      afficher('Ce lien YouTube n’est pas valide.');
      return;
    }
    try {
      await changerYoutube(d.id, id);
      afficher(id.isEmpty ? 'Vidéo retirée.' : 'Live YouTube ajouté.');
    } catch (e) {
      afficher('Échec : $e');
    }
  }

  Future<void> _supprimerArchive(BuildContext context, Direct d) async {
    final oui = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Supprimer ce direct ?'),
        content: Text('« ${d.titre} » et tout son fil seront définitivement supprimés.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (oui != true) return;
    try {
      await supprimerDirectArchive(d.id);
      afficher('Direct supprimé.');
      if (context.mounted) Navigator.of(context).pop();
    } catch (e) {
      afficher('Échec : $e');
    }
  }

  Future<void> _supprimer(BuildContext context, Direct d) async {
    final oui = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Supprimer ce direct ?'),
        content: const Text('Le direct et toutes ses mises à jour seront définitivement supprimés, sans être publiés comme article.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (oui != true) return;
    try {
      await supprimerDirect(d.id);
      afficher('Direct supprimé.');
      if (context.mounted) Navigator.of(context).pop();
    } catch (e) {
      afficher('Échec : $e');
    }
  }

  Future<void> _terminer(BuildContext context, Editeur ed, Direct d) async {
    var categorie = d.estMatch ? 'Sport' : 'Vie scolaire';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Terminer le direct ?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Le fil restera consultable comme un article dans la rubrique :'),
              const SizedBox(height: 12),
              DropdownButton<String>(
                value: categorie,
                isExpanded: true,
                items: [for (final c in categories) DropdownMenuItem(value: c, child: Text(c))],
                onChanged: (v) => set(() => categorie = v ?? categorie),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Terminer')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await terminerDirect(ed, d, categorie);
      afficher('Direct terminé. Il est rangé dans la rubrique $categorie.');
    } catch (e) {
      afficher('Échec : $e');
    }
  }
}

/// Chaque nouveau message du direct s'affiche en grand à l'écran pendant 30 secondes,
/// puis disparaît (il reste dans le fil).
class _Annonce extends StatefulWidget {
  const _Annonce({required this.directId, required this.surVideo});
  final String directId;
  final bool surVideo;

  @override
  State<_Annonce> createState() => _AnnonceState();
}

class _AnnonceState extends State<_Annonce> {
  static const _duree = Duration(seconds: 30);
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _abo;
  Timer? _minuteur;
  String? _dernierId;
  String? _texte;
  bool _premier = true;

  @override
  void initState() {
    super.initState();
    _abo = directs
        .doc(widget.directId)
        .collection('messages')
        .orderBy('date', descending: true)
        .limit(1)
        .snapshots()
        .listen((q) {
      if (q.docs.isEmpty) return;
      final m = MessageDirect.fromDoc(q.docs.first);
      if (m.id == _dernierId) return;
      _dernierId = m.id;
      final premier = _premier;
      _premier = false;
      if (m.texte.isEmpty) return;
      var reste = _duree;
      if (premier) {
        // À l'ouverture de la page : on n'affiche que ce qui est encore récent.
        reste = _duree - DateTime.now().difference(m.date);
        if (reste <= Duration.zero || reste > _duree) return;
      }
      _minuteur?.cancel();
      if (!mounted) return;
      setState(() => _texte = m.texte);
      _minuteur = Timer(reste, () {
        if (mounted) setState(() => _texte = null);
      });
    });
  }

  @override
  void dispose() {
    _abo?.cancel();
    _minuteur?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = _texte;
    final boite = t == null
        ? const SizedBox.shrink()
        : Container(
            key: ValueKey(t),
            width: double.infinity,
            margin: widget.surVideo ? EdgeInsets.zero : const EdgeInsets.fromLTRB(16, 0, 16, 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: widget.surVideo ? const Color(0xE6000000) : vertFonce,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(t,
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: widget.surVideo ? 14 : 17, fontWeight: FontWeight.w700, height: 1.3)),
          );
    return AnimatedSwitcher(duration: const Duration(milliseconds: 300), child: boite);
  }
}

/// Petit bandeau de score posé sur la vidéo, comme à la télévision :
/// les trois premières lettres de chaque équipe, puis le score.
class _ScoreSurVideo extends StatelessWidget {
  const _ScoreSurVideo({required this.directId, required this.depart});
  final String directId;
  final Direct depart;

  static String _code(String nom) {
    final n = nom.trim().toUpperCase();
    return n.length <= 3 ? n : n.substring(0, 3);
  }

  Widget _bloc(String texte, Color fond, Color couleur, {double marge = 10}) => Container(
        padding: EdgeInsets.symmetric(horizontal: marge, vertical: 5),
        color: fond,
        child: Text(texte, style: TextStyle(color: couleur, fontSize: 14, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
      );

  @override
  Widget build(BuildContext context) {
    // Le score se met à jour tout seul, même en plein écran.
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: directs.doc(directId).snapshots(),
      builder: (context, s) {
        final direct = (s.hasData && s.data!.exists) ? Direct.fromDoc(s.data!) : depart;
        return _bandeau(direct);
      },
    );
  }

  Widget _bandeau(Direct direct) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 4, offset: Offset(0, 1))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _bloc(_code(direct.equipeA), vertFonce, Colors.white),
            _bloc('${direct.scoreA}  –  ${direct.scoreB}', Colors.white, const Color(0xFF13261B), marge: 12),
            _bloc(_code(direct.equipeB), vertFonce, Colors.white),
          ],
        ),
      ),
    );
  }
}

class _Score extends StatelessWidget {
  const _Score({required this.direct, required this.modifiable});
  final Direct direct;
  final bool modifiable;

  Widget _equipe(String nom, int score, String champ) {
    return Expanded(
      child: Column(
        children: [
          Text(nom,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text('$score', style: titre(44, couleur: Colors.white)),
          if (modifiable)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Retirer un point',
                  onPressed: score > 0 ? () => changerScore(direct.id, champ, -1) : null,
                  icon: const Icon(Icons.remove_circle_outline, color: Colors.white70),
                ),
                IconButton(
                  tooltip: 'Ajouter un point',
                  onPressed: () => changerScore(direct.id, champ, 1),
                  icon: const Icon(Icons.add_circle, color: Colors.white, size: 30),
                ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      decoration: BoxDecoration(color: vert, borderRadius: BorderRadius.circular(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _equipe(direct.equipeA, direct.scoreA, 'scoreA'),
          Padding(
            padding: const EdgeInsets.only(top: 34),
            child: Text('–', style: titre(30, couleur: Colors.white70)),
          ),
          _equipe(direct.equipeB, direct.scoreB, 'scoreB'),
        ],
      ),
    );
  }
}

class _Composer extends StatefulWidget {
  const _Composer({required this.editeur, required this.direct});
  final Editeur editeur;
  final Direct direct;
  String get directId => direct.id;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _texte = TextEditingController();
  Uint8List? _photo;
  bool _envoi = false;

  Future<void> _choisir() async {
    final b = await choisirPhoto(ImageSource.camera);
    if (b != null) setState(() => _photo = b);
  }

  Future<void> _envoyer() async {
    final t = _texte.text.trim();
    if (t.isEmpty && _photo == null) return;
    setState(() => _envoi = true);
    try {
      await publierMessage(widget.editeur, widget.directId, t, _photo);
      _texte.clear();
      _photo = null;
    } catch (e) {
      afficher('Échec de l’envoi : $e');
    }
    if (mounted) setState(() => _envoi = false);
  }

  /// Publie tout de suite une phrase toute faite (un seul clic).
  Future<void> _rapide(String phrase, {String? champScore}) async {
    if (_envoi) return;
    setState(() => _envoi = true);
    try {
      if (champScore != null) changerScore(widget.directId, champScore, 1);
      await publierMessage(widget.editeur, widget.directId, phrase, null);
    } catch (e) {
      afficher('Échec de l’envoi : $e');
    }
    if (mounted) setState(() => _envoi = false);
  }

  Widget _puce(String libelle, String phrase, {String? champScore}) {
    return ActionChip(
      label: Text(libelle, style: const TextStyle(fontSize: 12)),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      backgroundColor: Colors.white,
      side: const BorderSide(color: bordureChamp),
      onPressed: _envoi
          ? null
          : () => champScore == null ? _rapide(phrase, champScore: champScore) : _but(phrase, champScore),
    );
  }

  /// Un but : on peut dire qui l’a marqué (facultatif).
  Future<void> _but(String phrase, String champScore) async {
    final buteur = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Qui a marqué ?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: buteur,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(hintText: 'Nom du joueur (ou laisse vide)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Publier le but')),
        ],
      ),
    );
    if (ok != true) return;
    final nom = buteur.text.trim();
    var detail = '';
    if (nom.isNotEmpty) detail = 'Marqué par $nom';
    final texte = detail.isEmpty ? phrase : phrase.replaceFirst('! ', '! $detail. ');
    await _rapide(texte, champScore: champScore);
  }

  Widget _groupe(String nom, List<Widget> puces) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: Text(nom, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: gris)),
        ),
        Wrap(spacing: 6, runSpacing: 0, children: puces),
      ],
    );
  }

  Widget _grosBouton(String libelle, String phrase, String champScore) {
    return Expanded(
      child: FilledButton(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 16),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        onPressed: _envoi ? null : () => _but(phrase, champScore),
        child: Text(libelle, textAlign: TextAlign.center),
      ),
    );
  }

  Widget _autres(List<Widget> puces) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 4),
        title: const Text('Autres actions', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        children: [Align(alignment: Alignment.centerLeft, child: Wrap(spacing: 6, runSpacing: 0, children: puces))],
      ),
    );
  }

  List<Widget> _phrasesRapides() {
    final d = widget.direct;
    if (d.estMatch) {
      final a = d.equipeA, b = d.equipeB;
      String score(int sa, int sb) => '$a $sa – $sb $b';
      return [
        Row(children: [
          _grosBouton('⚽ But\n$a', '⚽ BUT de $a ! ${score(d.scoreA + 1, d.scoreB)}', 'scoreA'),
          const SizedBox(width: 8),
          _grosBouton('⚽ But\n$b', '⚽ BUT de $b ! ${score(d.scoreA, d.scoreB + 1)}', 'scoreB'),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 4, runSpacing: 0, children: [
          _puce('Coup d’envoi', 'Coup d’envoi ! $a – $b.'),
          _puce('Mi-temps', 'Mi-temps : ${score(d.scoreA, d.scoreB)}'),
          _puce('Reprise', 'C’est reparti pour la seconde période.'),
          _puce('Fin du match', 'Fin du match : ${score(d.scoreA, d.scoreB)}'),
          _puce('Penalty $a', 'Penalty pour $a !'),
          _puce('Penalty $b', 'Penalty pour $b !'),
          _puce('Occasion $a', 'Belle occasion pour $a, mais le ballon passe à côté.'),
          _puce('Occasion $b', 'Belle occasion pour $b, mais le ballon passe à côté.'),
          _puce('Arrêt du gardien', 'Superbe arrêt du gardien !'),
          _puce('Corner', 'Corner.'),
          _puce('Faute', 'Faute sifflée par l’arbitre.'),
          _puce('🟨 Jaune', '🟨 Carton jaune.'),
          _puce('🟥 Rouge', '🟥 Carton rouge !'),
          _puce('Remplacement', 'Remplacement.'),
          _puce('Blessure', 'Le jeu est arrêté : un joueur est à terre.'),
          _puce('Temps additionnel', 'Du temps additionnel est annoncé.'),
        ]),
      ];
    }
    return [
      Wrap(spacing: 6, children: [
        _puce('Début du direct', 'Nous sommes en direct. Restez avec nous !'),
        _puce('Prise de parole', 'Prise de parole.'),
        _puce('Applaudissements', 'Applaudissements dans la salle.'),
        _puce('Fin', 'Fin de l’événement. Merci d’avoir suivi ce direct !'),
      ]),
      _autres([
        _puce('Les invités arrivent', 'Les invités et le public prennent place.'),
        _puce('C’est parti', 'C’est parti, la cérémonie commence.'),
        _puce('Remise des prix', 'C’est le moment de la remise des récompenses.'),
        _puce('Photo de groupe', 'Place à la photo de groupe.'),
        _puce('Pause', 'Petite pause, nous revenons dans un instant.'),
        _puce('On reprend', 'Nous reprenons.'),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: vertPale, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              initiallyExpanded: true,
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              title: const Text('Un clic, et c’est publié',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              children: _phrasesRapides(),
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _texte,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Que se passe-t-il ?'),
          ),
          if (_photo != null) ...[
            const SizedBox(height: 8),
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(_photo!, height: 120, width: double.infinity, fit: BoxFit.cover),
                ),
                Positioned(
                  top: 4,
                  right: 4,
                  child: InkWell(
                    onTap: () => setState(() => _photo = null),
                    child: const CircleAvatar(
                        radius: 13,
                        backgroundColor: Colors.black54,
                        child: Icon(Icons.close, size: 16, color: Colors.white)),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(
                tooltip: 'Prendre une photo',
                onPressed: _envoi ? null : _choisir,
                icon: const Icon(Icons.photo_camera_outlined, color: vert),
              ),
              const Spacer(),
              FilledButton(
                onPressed: _envoi ? null : _envoyer,
                style: FilledButton.styleFrom(minimumSize: const Size(140, 44)),
                child: Text(_envoi ? 'Envoi…' : 'Publier'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Fil extends StatelessWidget {
  const _Fil({required this.directId, required this.editeur, required this.match});
  final String directId;
  final Editeur? editeur;
  final bool match;

  @override
  Widget build(BuildContext context) {
    final heure = DateFormat('HH:mm');
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: directs.doc(directId).collection('messages').orderBy('date', descending: true).snapshots(),
      builder: (context, s) {
        if (!s.hasData) {
          return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
        }
        final messages = s.data!.docs.map(MessageDirect.fromDoc).toList();
        if (messages.isEmpty) return messageVide('Le direct commence dans un instant.');
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            children: [
              for (final m in messages)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: bordure))),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 52,
                        child: Text(heure.format(m.date),
                            style: const TextStyle(fontWeight: FontWeight.w700, color: rougeDirect, fontSize: 14)),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (m.texte.isNotEmpty)
                              Text(m.texte, style: const TextStyle(fontSize: 16, height: 1.45)),
                            if (m.octets != null) ...[
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.memory(m.octets!, fit: BoxFit.cover, width: double.infinity),
                              ),
                            ],
                            const SizedBox(height: 8),
                            _ReactionsMessage(directId: directId, message: m, match: match),
                          ],
                        ),
                      ),
                      if (editeur != null && (editeur!.estAdmin || editeur!.uid == m.auteurId) && m.texte.isNotEmpty)
                        IconButton(
                          tooltip: 'Modifier',
                          icon: const Icon(Icons.edit_outlined, size: 20, color: gris),
                          onPressed: () => _modifier(context, directId, m),
                        ),
                      if (editeur != null && (editeur!.estAdmin || editeur!.uid == m.auteurId))
                        IconButton(
                          tooltip: 'Supprimer',
                          icon: const Icon(Icons.delete_outline, size: 20, color: gris),
                          onPressed: () => supprimerMessage(directId, m.id),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

Future<void> _modifier(BuildContext context, String directId, MessageDirect m) async {
  final c = TextEditingController(text: m.texte);
  final nouveau = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Modifier le message'),
      content: TextField(controller: c, autofocus: true, minLines: 2, maxLines: 6),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Enregistrer')),
      ],
    ),
  );
  if (nouveau == null || nouveau.isEmpty || nouveau == m.texte) return;
  try {
    await modifierMessage(directId, m.id, nouveau);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Modification impossible.')));
    }
  }
}

class LancerDirect extends StatefulWidget {
  const LancerDirect({super.key, required this.editeur});
  final Editeur editeur;

  @override
  State<LancerDirect> createState() => _LancerDirectState();
}

class _LancerDirectState extends State<LancerDirect> {
  final _titre = TextEditingController();
  final _a = TextEditingController();
  final _b = TextEditingController();
  final _yt = TextEditingController();
  bool _match = false;
  final _reporter = TextEditingController();

  Future<void> _lancer() async {
    final t = _titre.text.trim();
    if (t.isEmpty) {
      afficher('Donnez un titre au direct.');
      return;
    }
    if (_match && (_a.text.trim().isEmpty || _b.text.trim().isEmpty)) {
      afficher('Indiquez les deux équipes.');
      return;
    }
    final lien = _yt.text.trim();
    final yt = lien.isEmpty ? '' : idYoutube(lien);
    if (yt == null) {
      afficher('Ce lien YouTube n’est pas valide.');
      return;
    }
    final id = await lancerDirect(
        widget.editeur, t, _match ? _a.text.trim() : '', _match ? _b.text.trim() : '', yt, _reporter.text.trim());
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => PageDirect(directId: id)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: rougeDirect,
        foregroundColor: Colors.white,
        surfaceTintColor: rougeDirect,
        title: const Text('Lancer un direct', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Titre', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          TextField(
            controller: _titre,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Ex. : Finale du tournoi inter-classes'),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _match,
            onChanged: (v) => setState(() => _match = v),
            title: const Text('C’est un match (afficher un score)'),
          ),
          if (_match) ...[
            TextField(controller: _a, decoration: const InputDecoration(labelText: 'Équipe 1')),
            const SizedBox(height: 10),
            TextField(controller: _b, decoration: const InputDecoration(labelText: 'Équipe 2')),
          ],
          const SizedBox(height: 14),
          const Text('Nom du reporter (facultatif)', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          TextField(
            controller: _reporter,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(hintText: 'Affiché sous le titre du direct'),
          ),
          const SizedBox(height: 14),
          const Text('Live YouTube (facultatif)', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          TextField(
            controller: _yt,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(hintText: 'Collez le lien du live YouTube'),
          ),
          const SizedBox(height: 12),
          const Text(
            'Une notification sera envoyée à tous les lecteurs. Les membres de la rédaction pourront publier des mises à jour jusqu’à ce que vous terminiez le direct.',
            style: TextStyle(fontSize: 13, color: gris, height: 1.4),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _lancer,
            style: FilledButton.styleFrom(backgroundColor: rougeDirect),
            child: const Text('Lancer le direct'),
          ),
        ],
      ),
    );
  }
}

class _ReactionsMessage extends StatefulWidget {
  const _ReactionsMessage({required this.directId, required this.message, required this.match});
  final String directId;
  final MessageDirect message;
  final bool match;

  @override
  State<_ReactionsMessage> createState() => _ReactionsMessageState();
}

class _ReactionsMessageState extends State<_ReactionsMessage> {
  String? _choix;

  static const _emojisMatch = ['👏', '🔥', '😂', '❤️'];
  static const _emojisEvenement = ['👏', '❤️', '🎉', '🙏'];

  @override
  void initState() {
    super.initState();
    maReactionMessage(widget.message.id).then((v) {
      if (mounted) setState(() => _choix = v);
    });
  }

  void _toucher(String e) {
    final apres = _choix == e ? null : e;
    reagirMessage(widget.directId, widget.message.id, _choix, apres);
    setState(() => _choix = apres);
  }

  @override
  Widget build(BuildContext context) {
    final emojis = widget.match ? _emojisMatch : _emojisEvenement;
    return Wrap(
      spacing: 6,
      children: [
        for (final e in emojis)
          InkWell(
            onTap: () => _toucher(e),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: _choix == e ? vertPale : Colors.transparent,
                border: Border.all(color: _choix == e ? vert : bordureChamp),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(e, style: const TextStyle(fontSize: 14)),
                  if ((widget.message.reactions[e] ?? 0) > 0) ...[
                    const SizedBox(width: 4),
                    Text('${widget.message.reactions[e]}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: vert)),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}
