import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'modeles.dart';
import 'professeurs.dart' show creerCompteAuthentification, messageErreurAuth;
import 'theme.dart';
import 'widgets.dart';

const domaineComptes = 'lfanews.com';

final _editeurs = FirebaseFirestore.instance.collection('editeurs');
final _inscriptions = FirebaseFirestore.instance.collection('inscriptions');

/// Autorisations que le responsable peut accorder à chaque utilisateur.
const droitsDisponibles = <String, String>{
  'publier': 'Publier ses articles sans validation',
  'direct': 'Lancer et terminer des directs',
  'emission': 'Programmer des émissions',
  'video': 'Ajouter des vidéos',
};

/// « Fatou Ndiaye » → « fatou.ndiaye » : lettres, chiffres, point, tiret, tiret bas.
String nettoyerNomUtilisateur(String s) {
  const accents = 'àâäáãåèêëéìîïíòôöóõùûüúçñ';
  const sans = 'aaaaaaeeeeiiiiooooouuuucn';
  var t = s.toLowerCase().trim();
  for (var i = 0; i < accents.length; i++) {
    t = t.replaceAll(accents[i], sans[i]);
  }
  return t.replaceAll(RegExp(r'[^a-z0-9._-]'), '');
}

/// Ce que la personne tape à la connexion : un nom d'utilisateur ou une adresse e-mail.
String emailDepuisIdentifiant(String saisie) {
  final s = saisie.trim();
  if (s.contains('@')) return s;
  return '${nettoyerNomUtilisateur(s)}@$domaineComptes';
}

String _nomComplet(String prenom, String nom) => '${prenom.trim()} ${nom.trim()}'.trim();

/// Envoie une demande d'inscription. Renvoie un message d'erreur, ou null si tout va bien.
Future<String?> demanderInscription({
  required String utilisateur,
  required String prenom,
  required String nom,
  required String motDePasse,
  required List<String> rubriques,
}) async {
  final u = nettoyerNomUtilisateur(utilisateur);
  if (u.length < 3) return 'Le nom d’utilisateur doit contenir au moins 3 caractères (lettres, chiffres, point).';
  if (prenom.trim().isEmpty || nom.trim().isEmpty) return 'Indiquez votre prénom et votre nom.';
  if (motDePasse.length < 6) return 'Le mot de passe doit contenir au moins 6 caractères.';
  if (rubriques.isEmpty) return 'Choisissez au moins une rubrique.';
  final email = '$u@$domaineComptes';
  final auth = FirebaseAuth.instance;
  try {
    UserCredential cred;
    try {
      cred = await auth.createUserWithEmailAndPassword(email: email, password: motDePasse);
    } on FirebaseAuthException catch (e) {
      if (e.code != 'email-already-in-use') rethrow;
      // Compte ancien (supprimé de la rédaction mais encore présent) : même mot de passe = nouvelle demande.
      try {
        cred = await auth.signInWithEmailAndPassword(email: email, password: motDePasse);
      } on FirebaseAuthException {
        return 'Ce nom d’utilisateur est déjà pris. Choisissez-en un autre.';
      }
      final fiche = await _editeurs.doc(cred.user!.uid).get();
      if (fiche.exists) {
        await auth.signOut();
        return 'Ce nom d’utilisateur est déjà pris. Choisissez-en un autre.';
      }
    }
    await _inscriptions.doc(cred.user!.uid).set({
      'username': u,
      'prenom': prenom.trim(),
      'nom': nom.trim(),
      'rubriques': rubriques,
      'date': FieldValue.serverTimestamp(),
    });
    await auth.signOut();
    return null;
  } on FirebaseAuthException catch (e) {
    return messageErreurAuth(e);
  } catch (e) {
    return 'Échec de l’inscription : $e';
  }
}

/// Le texte à montrer quand quelqu'un se connecte mais n'a pas (encore) accès.
Future<String> messageSansAcces(String uid) async {
  try {
    final d = await _inscriptions.doc(uid).get();
    if (d.exists) return 'Votre inscription est en attente. Le responsable doit l’accepter.';
  } catch (_) {}
  return "Ce compte n'a pas accès à la rédaction. Demandez au responsable.";
}

// ---------------------------------------------------------------------------
// Écran d'inscription (côté rédacteur)
// ---------------------------------------------------------------------------

class PageInscription extends StatefulWidget {
  const PageInscription({super.key});

  @override
  State<PageInscription> createState() => _PageInscriptionState();
}

class _PageInscriptionState extends State<PageInscription> {
  final _u = TextEditingController();
  final _prenom = TextEditingController();
  final _nom = TextEditingController();
  final _mdp = TextEditingController();
  final _rubriques = <String>{};
  bool _envoi = false;
  bool _fait = false;
  String? _erreur;

  Future<void> _envoyer() async {
    setState(() {
      _envoi = true;
      _erreur = null;
    });
    final e = await demanderInscription(
      utilisateur: _u.text,
      prenom: _prenom.text,
      nom: _nom.text,
      motDePasse: _mdp.text,
      rubriques: _rubriques.toList(),
    );
    if (!mounted) return;
    setState(() {
      _envoi = false;
      _erreur = e;
      _fait = e == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Inscription', style: titre(22, couleur: Colors.white))),
      body: _fait
          ? Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.check_circle, color: vert, size: 64),
                  const SizedBox(height: 16),
                  Text('Demande envoyée', style: titre(24)),
                  const SizedBox(height: 10),
                  Text(
                    'Le responsable de la rédaction va examiner votre inscription. Une fois acceptée, connectez-vous avec le nom d’utilisateur « ${nettoyerNomUtilisateur(_u.text)} » et votre mot de passe.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15, height: 1.5, color: gris),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Retour')),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'Créez votre compte de rédacteur. Votre prénom et votre nom signeront automatiquement vos articles.',
                  style: TextStyle(fontSize: 15, height: 1.5, color: gris),
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: _u,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: 'Nom d’utilisateur', helperText: 'Ex. : fatou.ndiaye'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _prenom,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Prénom'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _nom,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Nom'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _mdp,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Mot de passe', helperText: '6 caractères au moins'),
                ),
                const SizedBox(height: 18),
                const Text('Vos rubriques', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                SelectionRubriques(choisies: _rubriques, onChange: () => setState(() {})),
                if (_erreur != null) ...[
                  const SizedBox(height: 12),
                  Text(_erreur!, style: const TextStyle(color: orangeUrgent, fontSize: 14)),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _envoi ? null : _envoyer,
                  child: Text(_envoi ? 'Envoi…' : 'Demander mon inscription'),
                ),
              ],
            ),
    );
  }
}

class SelectionRubriques extends StatelessWidget {
  const SelectionRubriques({super.key, required this.choisies, required this.onChange});
  final Set<String> choisies;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final c in categories)
          FilterChip(
            label: Text(c),
            selected: choisies.contains(c),
            onSelected: (v) {
              v ? choisies.add(c) : choisies.remove(c);
              onChange();
            },
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Gestion des utilisateurs (côté responsable)
// ---------------------------------------------------------------------------

class GestionUtilisateurs extends StatelessWidget {
  const GestionUtilisateurs({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('Utilisateurs', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AjouterUtilisateur())),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 14)),
              icon: const Icon(Icons.person_add_alt, size: 18),
              label: const Text('Ajouter'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _inscriptions.snapshots(),
          builder: (context, s) {
            final docs = s.data?.docs ?? [];
            if (docs.isEmpty) return const SizedBox.shrink();
            return Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFFFF4E5), borderRadius: BorderRadius.circular(12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${docs.length} inscription${docs.length > 1 ? 's' : ''} à accepter',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  for (final d in docs) _LigneInscription(doc: d),
                ],
              ),
            );
          },
        ),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _editeurs.snapshots(),
          builder: (context, s) {
            if (s.hasError) return messageVide('Impossible de charger les utilisateurs.');
            if (!s.hasData) {
              return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
            }
            final liste = s.data!.docs.where((d) {
              final r = (d.data()['role'] ?? '').toString();
              return r != 'admin' && r != 'professeur';
            }).toList()
              ..sort((a, b) => (a.data()['nom'] ?? '').toString().compareTo((b.data()['nom'] ?? '').toString()));
            if (liste.isEmpty) return messageVide('Aucun utilisateur pour le moment.');
            return Column(children: [for (final d in liste) _LigneUtilisateur(doc: d)]);
          },
        ),
      ],
    );
  }
}

const _courts = {'publier': 'publier', 'direct': 'directs', 'emission': 'émissions', 'video': 'vidéos'};

List<String> _liste(Object? v) => (v is List) ? v.map((e) => e.toString()).toList() : <String>[];

class _LigneInscription extends StatelessWidget {
  const _LigneInscription({required this.doc});
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;

  @override
  Widget build(BuildContext context) {
    final d = doc.data();
    final nom = _nomComplet((d['prenom'] ?? '').toString(), (d['nom'] ?? '').toString());
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(nom, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text('@${d['username']} · ${_liste(d['rubriques']).join(', ')}',
          style: const TextStyle(fontSize: 12, color: gris)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Refuser',
            icon: const Icon(Icons.close, color: orangeUrgent),
            onPressed: () async {
              if (await confirmer(context, 'Refuser cette inscription ?', nom)) {
                await _inscriptions.doc(doc.id).delete();
              }
            },
          ),
          IconButton(
            tooltip: 'Accepter',
            icon: const Icon(Icons.check_circle, color: vert),
            onPressed: () async {
              final r = await dialogueDroits(context, titreDialogue: 'Accepter $nom',
                  rubriques: _liste(d['rubriques']).toSet(), droits: <String>{});
              if (r == null) return;
              try {
                final lot = FirebaseFirestore.instance.batch();
                lot.set(_editeurs.doc(doc.id), {
                  'nom': nom,
                  'prenom': d['prenom'],
                  'nomFamille': d['nom'],
                  'username': d['username'],
                  'role': 'eleve',
                  'rubriques': r.rubriques.toList(),
                  'droits': r.droits.toList(),
                });
                lot.delete(_inscriptions.doc(doc.id));
                await lot.commit();
                afficher('$nom a été accepté.');
              } catch (e) {
                afficher('Échec : $e');
              }
            },
          ),
        ],
      ),
    );
  }
}

Future<bool> confirmer(BuildContext context, String titreDialogue, String texte) async {
  final oui = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(titreDialogue),
      content: Text(texte),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Confirmer')),
      ],
    ),
  );
  return oui == true;
}

class ReglagesUtilisateur {
  ReglagesUtilisateur(this.rubriques, this.droits);
  final Set<String> rubriques;
  final Set<String> droits;
}

Future<ReglagesUtilisateur?> dialogueDroits(
  BuildContext context, {
  required String titreDialogue,
  required Set<String> rubriques,
  required Set<String> droits,
}) {
  final r = {...rubriques};
  final d = {...droits};
  return showDialog<ReglagesUtilisateur>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(titreDialogue),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Rubriques', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              SelectionRubriques(choisies: r, onChange: () => set(() {})),
              const SizedBox(height: 14),
              const Text('Autorisations', style: TextStyle(fontWeight: FontWeight.w700)),
              for (final e in droitsDisponibles.entries)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: d.contains(e.key),
                  title: Text(e.value, style: const TextStyle(fontSize: 14)),
                  onChanged: (v) => set(() => v == true ? d.add(e.key) : d.remove(e.key)),
                ),
              const Text('Tout utilisateur peut proposer des articles : ils paraissent après votre validation.',
                  style: TextStyle(fontSize: 12, color: gris)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
          TextButton(
            onPressed: () => Navigator.pop(c, ReglagesUtilisateur(r, d)),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    ),
  );
}

class _LigneUtilisateur extends StatelessWidget {
  const _LigneUtilisateur({required this.doc});
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;

  @override
  Widget build(BuildContext context) {
    final d = doc.data();
    final nom = (d['nom'] ?? '').toString();
    final droits = _liste(d['droits']);
    final rubriques = _liste(d['rubriques']);
    final u = (d['username'] ?? '').toString();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const CircleAvatar(backgroundColor: vertPale, child: Icon(Icons.person_outline, color: vert)),
      title: Text(nom, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(
        [
          if (u.isNotEmpty) '@$u',
          rubriques.isEmpty ? 'Toutes rubriques' : rubriques.join(', '),
          if (droits.isNotEmpty) 'Autorisé : ${droits.map((x) => _courts[x] ?? x).join(', ')}',
        ].join('\n'),
        style: const TextStyle(fontSize: 12, color: gris, height: 1.4),
      ),
      isThreeLine: true,
      trailing: PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert, color: gris),
        onSelected: (v) async {
          if (v == 'droits') {
            final r = await dialogueDroits(context,
                titreDialogue: nom, rubriques: rubriques.toSet(), droits: droits.toSet());
            if (r == null) return;
            try {
              await _editeurs.doc(doc.id).update({'rubriques': r.rubriques.toList(), 'droits': r.droits.toList()});
              afficher('Modifications enregistrées.');
            } catch (e) {
              afficher('Échec : $e');
            }
          } else {
            if (!await confirmer(context, 'Supprimer cet utilisateur ?',
                '$nom ne pourra plus se connecter à la rédaction. Ses articles déjà publiés restent en ligne.')) return;
            try {
              await _editeurs.doc(doc.id).delete();
              afficher('$nom a été supprimé.');
            } catch (e) {
              afficher('Échec : $e');
            }
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'droits', child: Text('Rubriques et autorisations')),
          PopupMenuItem(value: 'supprimer', child: Text('Supprimer')),
        ],
      ),
    );
  }
}

class AjouterUtilisateur extends StatefulWidget {
  const AjouterUtilisateur({super.key});

  @override
  State<AjouterUtilisateur> createState() => _AjouterUtilisateurState();
}

class _AjouterUtilisateurState extends State<AjouterUtilisateur> {
  final _u = TextEditingController();
  final _prenom = TextEditingController();
  final _nom = TextEditingController();
  final _mdp = TextEditingController();
  final _rubriques = <String>{};
  final _droits = <String>{};
  bool _envoi = false;

  Future<void> _creer() async {
    final u = nettoyerNomUtilisateur(_u.text);
    if (u.length < 3) return afficher('Le nom d’utilisateur doit contenir au moins 3 caractères.');
    if (_prenom.text.trim().isEmpty || _nom.text.trim().isEmpty) return afficher('Indiquez le prénom et le nom.');
    if (_mdp.text.length < 6) return afficher('Le mot de passe doit contenir au moins 6 caractères.');
    setState(() => _envoi = true);
    try {
      final uid = await creerCompteAuthentification('$u@$domaineComptes', _mdp.text);
      await _editeurs.doc(uid).set({
        'nom': _nomComplet(_prenom.text, _nom.text),
        'prenom': _prenom.text.trim(),
        'nomFamille': _nom.text.trim(),
        'username': u,
        'role': 'eleve',
        'rubriques': _rubriques.toList(),
        'droits': _droits.toList(),
      });
      afficher('Compte créé : $u');
      if (mounted) Navigator.of(context).pop();
    } on FirebaseAuthException catch (e) {
      afficher(e.code == 'email-already-in-use' ? 'Ce nom d’utilisateur est déjà pris.' : messageErreurAuth(e));
      if (mounted) setState(() => _envoi = false);
    } catch (e) {
      afficher('Échec : $e');
      if (mounted) setState(() => _envoi = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ajouter un utilisateur', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextField(controller: _u, autocorrect: false, decoration: const InputDecoration(labelText: 'Nom d’utilisateur')),
          const SizedBox(height: 12),
          TextField(
              controller: _prenom,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Prénom')),
          const SizedBox(height: 12),
          TextField(
              controller: _nom,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nom')),
          const SizedBox(height: 12),
          TextField(controller: _mdp, decoration: const InputDecoration(labelText: 'Mot de passe (6 caractères au moins)')),
          const SizedBox(height: 18),
          const Text('Rubriques', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          SelectionRubriques(choisies: _rubriques, onChange: () => setState(() {})),
          const SizedBox(height: 14),
          const Text('Autorisations', style: TextStyle(fontWeight: FontWeight.w700)),
          for (final e in droitsDisponibles.entries)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _droits.contains(e.key),
              title: Text(e.value, style: const TextStyle(fontSize: 14)),
              onChanged: (v) => setState(() => v == true ? _droits.add(e.key) : _droits.remove(e.key)),
            ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _envoi ? null : _creer, child: Text(_envoi ? 'Création…' : 'Créer le compte')),
        ],
      ),
    );
  }
}
