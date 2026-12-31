# Karapps

Les applis de Jérôme, accessibles depuis n'importe quel PC.

- **Site (verrouillé par mot de passe maître)** : https://karapps-fr.github.io
- **Installer Karapps sur un PC Windows** : [karapps-installation.exe](https://github.com/karapps-fr/karapps-fr.github.io/releases/latest/download/karapps-installation.exe)
  (choix de l'emplacement, puis des applis à installer)

## Partager une seule appli
Chaque appli a sa page publique, avec son propre installeur :

| Appli | Lien à envoyer |
|---|---|
| Téléchargeur de vidéos | https://karapps-fr.github.io/telechargeur-videos/ |
| Enlève voix | https://karapps-fr.github.io/enleve-voix/ |
| Trouve Caméra | https://karapps-fr.github.io/trouve-camera/ |
| Karash Boost | https://karapps-fr.github.io/karash-boost/ |
| Maison 3D | https://karapps-fr.github.io/maison-3d/ |
| Bac à sable et VM | https://karapps-fr.github.io/bac-a-sable/ |
| Grand Ménage | https://karapps-fr.github.io/grand-menage/ |
| Mon Coffre | https://karapps-fr.github.io/mon-coffre/ |
| BeatLab (dans le navigateur) | https://karapps-fr.github.io/beatlab/ |

Dans le lanceur : clic droit sur une tuile → « Copier le lien de partage ».
Sur le site : bouton « Partager » de la tuile.

## Installation sur un nouveau PC
1. Télécharger `karapps-installation.exe` (lien ci-dessus, ou bouton du site).
2. Si Windows affiche « Windows a protégé votre ordinateur » : « Informations complémentaires » → « Exécuter quand même ».
3. Choisir l'emplacement (par défaut `C:\Karapps`), puis cocher les applis voulues.
4. Raccourci **Karapps** sur le Bureau → taper le mot de passe maître (case « Se souvenir sur ce PC » possible).
5. Une appli non installée s'affiche en gris : un clic l'installe.

## Sécurité
- Le lanceur et le site demandent le **mot de passe maître**. Les liens privés (EntrApps, Home Assistant…)
  sont dans `docs/coffre.json`, **chiffré** (AES-256-GCM, clé dérivée par PBKDF2-SHA256 en 600 000 tours) :
  illisible sans le mot de passe, même en lisant ce dépôt.
- Le mot de passe n'est enregistré nulle part. « Se souvenir sur ce PC » garde seulement la clé, protégée par
  Windows (DPAPI, liée à la session Windows). Bouton « Verrouiller » pour l'effacer.
- Ce dépôt est public : il ne contient que le code des applis publiques, jamais les données personnelles.

## Mises à jour (sur le PC de développement)
- Modifier une appli dans son dossier de travail (`D:\Claude\...`), augmenter sa `version` dans `catalogue.json`,
  puis lancer `python outils\publier.py`. Les installeurs, le site et la « release » GitHub sont refaits.
- Sur un PC dont les dossiers de travail ne sont pas tous à jour : `python outils\publier.py --seulement id1,id2`.
  Seules ces applis sont recopiées et refaites, les autres gardent leur version publiée.
- Sur les autres PC, la tuile affiche « Mise à jour disponible » : clic droit → « Mettre à jour ».
- Changer le mot de passe ou la liste privée : modifier `prive\prive.json` (reste sur le PC), lancer
  `outils\coffre.pyw`, puis `python outils\publier.py --site`.

## Contenu
| Dossier | Rôle |
|---|---|
| `catalogue.json` | liste des applis publiques (source de tout le reste) |
| `lanceur/` | le lanceur Karapps (Python/Tkinter) et le coffre |
| `apps/` | copie des applis Windows (faite par `publier.py`) |
| `installeurs/` | scripts Inno Setup (générés) |
| `docs/` | le site GitHub Pages |
| `outils/` | `publier.py` (publication) et `coffre.pyw` (mot de passe maître) |

## Historique des versions
- **31/12/2026** : ajout de Bac à sable et VM 1.0, Grand Ménage 1.0 et Mon Coffre 1.0.
  `publier.py --seulement` pour ne publier que certaines applis.
- **2.1 — 06/12/2026** : nouveau design sombre « cartes détaillées » (menu Mes applis / Privé / Mises à jour,
  recherche, bouton d'action sur chaque carte). Le lanceur et le site utilisent la même page
  (`lanceur/interface.html`) ; le lanceur l'affiche dans une fenêtre Edge via un petit serveur local protégé
  par un jeton. Maison 3D 2.0.1 : démarrage plus fiable.
- **06/12/2026** : Maison 3D 2.0 devient un logiciel Windows (installeur, marche sans internet,
  maison enregistrée automatiquement dans `Documents\Maison 3D` avec une copie de sécurité par jour).
- **05/12/2026** : BeatLab devient une appli publique (page dans le navigateur, export WAV direct).
- **2.0.1 — 05/12/2026** : nouvelle adresse https://karapps-fr.github.io (organisation GitHub « karapps-fr » ;
  le nom « karapps » était déjà pris). Réinstaller le lanceur sur les PC déjà équipés.
- **2.0 — 05/12/2026** : création de Karapps. Lanceur verrouillé par mot de passe maître, site github.io,
  installeur complet avec choix de l'emplacement et des applis, un installeur par appli pour le partage,
  mises à jour depuis le lanceur. Remplace l'ancien lanceur « Mes applis » 1.0 (`D:\Claude\Lanceur`).
