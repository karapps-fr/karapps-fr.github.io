# Karapps

Les applis de Jérôme, accessibles depuis n'importe quel PC.

- **Site (verrouillé par mot de passe maître)** : https://jbazin77.github.io/karapps
- **Installer Karapps sur un PC Windows** : [karapps-installation.exe](https://github.com/jbazin77/karapps/releases/latest/download/karapps-installation.exe)
  (choix de l'emplacement, puis des applis à installer)

## Partager une seule appli
Chaque appli a sa page publique, avec son propre installeur :

| Appli | Lien à envoyer |
|---|---|
| Téléchargeur de vidéos | https://jbazin77.github.io/karapps/telechargeur-videos/ |
| Enlève voix | https://jbazin77.github.io/karapps/enleve-voix/ |
| Trouve Caméra | https://jbazin77.github.io/karapps/trouve-camera/ |
| Karash Boost | https://jbazin77.github.io/karapps/karash-boost/ |
| Maison 3D (dans le navigateur) | https://jbazin77.github.io/karapps/maison-3d/ |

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
- **2.0 — 05/12/2026** : création de Karapps. Lanceur verrouillé par mot de passe maître, site github.io,
  installeur complet avec choix de l'emplacement et des applis, un installeur par appli pour le partage,
  mises à jour depuis le lanceur. Remplace l'ancien lanceur « Mes applis » 1.0 (`D:\Claude\Lanceur`).
