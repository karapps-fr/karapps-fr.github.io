# -*- coding: utf-8 -*-
"""Karapps — publication (à lancer sur le PC de développement).

  python outils\\publier.py                 tout : copie des applis, installeurs, site, GitHub
  python outils\\publier.py --local         prépare tout sans rien envoyer sur GitHub
  python outils\\publier.py --site          met seulement le site à jour (pas d'installeurs)
  python outils\\publier.py --seulement a,b  ne copie et ne refait que ces applis ; les autres gardent leur
                                            code du depot et leur installeur de la derniere release (utile
                                            sur un PC dont les dossiers de travail ne sont pas a jour)

Étapes :
 1. copie chaque appli de son dossier de travail (D:\\Claude\\...) vers apps\\<id>
    (sans env, résultats, téléchargements…) ;
 2. fabrique un installeur Inno Setup par appli + l'installeur complet Karapps (build\\) ;
 3. génère le site (docs\\) : catalogue public, pages de partage, applis web ;
 4. envoie sur GitHub (git push) et crée une « release » avec les installeurs.
"""
import datetime
import html
import json
import os
import shutil
import subprocess
import sys
import urllib.request

RACINE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DOCS = os.path.join(RACINE, "docs")
BUILD = os.path.join(RACINE, "build")
INSTALLEURS = os.path.join(RACINE, "installeurs")
ISCC = os.path.join(os.environ["LOCALAPPDATA"], "Programs", "Inno Setup 6", "ISCC.exe")
CHAMPS_PUBLICS = ("id", "nom", "description", "icone", "couleur", "version", "genre", "inno_appid",
                  "lancer", "taille")


def etape(texte):
    print("\n=== " + texte, flush=True)


def lancer(commande, **options):
    print("  > " + " ".join(commande), flush=True)
    subprocess.run(commande, check=True, cwd=RACINE, **options)


def lire_catalogue():
    with open(os.path.join(RACINE, "catalogue.json"), encoding="utf-8-sig") as f:
        return json.load(f)


def inno(texte):
    """Met une valeur entre guillemets pour Inno Setup (les guillemets internes sont doublés)."""
    return '"' + texte.replace('"', '""') + '"'


def nom_composant(identifiant):
    return identifiant.replace("-", "_")


# ------------------------------------------------------------------ 1. copie des applis
def copier_applis(catalogue, seulement=None):
    etape("Copie des applis")
    for appli in catalogue["applis"]:
        if seulement and appli["id"] not in seulement:
            continue
        if appli["genre"] == "windows":
            cible = os.path.join(RACINE, "apps", appli["id"])
            commande = ["robocopy", appli["source"], cible, "/MIR", "/NFL", "/NDL", "/NJH", "/NJS", "/NP",
                        "/XD"] + [os.path.join(appli["source"], x) for x in appli.get("exclure", [])] + \
                       ["__pycache__", "/XF"] + appli.get("exclure", []) + ["*.log", "*.pyc"]
            code = subprocess.run(commande, cwd=RACINE).returncode
            if code >= 8:
                raise RuntimeError("robocopy a échoué pour " + appli["id"])
            print("  %s : copié" % appli["id"])
        elif appli["genre"] == "web":
            os.makedirs(os.path.join(DOCS, appli["id"]), exist_ok=True)
            shutil.copyfile(appli["source_html"], os.path.join(DOCS, appli["id"], "app.html"))
            print("  %s : copié dans le site" % appli["id"])


# ------------------------------------------------------------------ 2. installeurs
ENTETE_ISS = r"""; Fichier généré par outils\publier.py : ne pas modifier à la main.
[Setup]
AppId=__APPID__
AppName=__NOM__
AppVersion=__VERSION__
AppVerName=__NOM__ __VERSION__
AppPublisher=Karapps
AppPublisherURL=https://karapps-fr.github.io
DefaultDirName={sd}\Karapps\__DOSSIER__
DisableDirPage=no
UsePreviousAppDir=yes
DefaultGroupName=Karapps
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\build
OutputBaseFilename=__SORTIE__
SetupIconFile=..\lanceur\karapps.ico
UninstallDisplayIcon={app}\__ICONE_DESINSTALLATION__
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"
"""


def iss_appli(appli):
    texte = ENTETE_ISS
    remplacements = {"__APPID__": "Karapps." + appli["id"], "__NOM__": appli["nom"],
                     "__VERSION__": appli["version"], "__DOSSIER__": appli["id"],
                     "__SORTIE__": appli["id"] + "-installation", "__ICONE_DESINSTALLATION__": ""}
    lancer_ = appli["lancer"]
    if "programme" in lancer_:
        cible, parametres = "{app}\\" + lancer_["programme"], '"{app}\\%s"' % lancer_["arguments"]
    else:
        cible, parametres = "{app}\\" + lancer_["fichier"], ""
    for cle, valeur in remplacements.items():
        texte = texte.replace(cle, valeur)
    texte = texte.replace("UninstallDisplayIcon={app}\\\n", "")
    icone = ""
    if appli.get("icone_windows"):
        icone = '; IconFilename: "{sys}\\shell32.dll"; IconIndex: %d' % appli["icone_windows"]
    lignes = [texte, "[Tasks]",
              'Name: "bureau"; Description: "Créer un raccourci sur le Bureau"']
    demarrage = appli.get("raccourci_demarrage")
    if demarrage:
        lignes.append('Name: "demarrage"; Description: "%s"' % demarrage["question"])
    lignes += ["", "[Files]",
               'Source: "..\\apps\\%s\\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion'
               % appli["id"], "", "[Icons]"]
    for groupe, tache in (("{userdesktop}", "bureau"), ("{userprograms}\\Karapps", None)):
        ligne = 'Name: "%s\\%s"; Filename: "%s"; WorkingDir: "{app}"%s' % (groupe, appli["nom"], cible, icone)
        if parametres:
            ligne += "; Parameters: %s" % inno(parametres)
        if tache:
            ligne += '; Tasks: %s' % tache
        lignes.append(ligne)
    for extra in appli.get("raccourcis_en_plus", []):
        lignes.append('Name: "{userprograms}\\Karapps\\%s"; Filename: "{app}\\%s"; WorkingDir: "{app}"'
                      % (extra["nom"], extra["fichier"]))
    if demarrage:
        lignes.append('Name: "{userstartup}\\%s"; Filename: "{app}\\%s"; Parameters: """{app}\\%s"""; '
                      'WorkingDir: "{app}"; Tasks: demarrage'
                      % (demarrage["nom"], demarrage["programme"], demarrage["arguments"]))
    lignes += ["", "[Run]"]
    if appli.get("installation"):
        lignes += ['Filename: "{cmd}"; Parameters: "/c ""{app}\\%s"" auto"; WorkingDir: "{app}"; '
                   'StatusMsg: "Installation des composants (Python, bibliothèques…). Cela peut prendre '
                   'plusieurs minutes, la fenêtre noire se fermera toute seule."; Flags: waituntilterminated'
                   % appli["installation"]]
        if demarrage:
            lignes.append('Filename: "{app}\\%s"; Parameters: """{app}\\%s"""; WorkingDir: "{app}"; '
                          'Flags: nowait runhidden; Tasks: demarrage'
                          % (demarrage["programme"], demarrage["arguments"]))
    lignes.append('Filename: "%s"; Parameters: %s; WorkingDir: "{app}"; Description: "Ouvrir %s"; '
                  'Flags: postinstall nowait skipifsilent shellexec' % (cible, inno(parametres), appli["nom"]))
    lignes += ["", "[UninstallDelete]", 'Type: filesandordirs; Name: "{app}\\env"',
               'Type: filesandordirs; Name: "{app}\\__pycache__"', 'Type: filesandordirs; Name: "{app}\\modeles"']
    return "\n".join(lignes) + "\n"


def iss_karapps(catalogue):
    windows = [a for a in catalogue["applis"] if a["genre"] in ("windows", "windows-externe")]
    texte = ENTETE_ISS
    for cle, valeur in {"__APPID__": "Karapps", "__NOM__": "Karapps", "__VERSION__": catalogue["version_karapps"],
                        "__DOSSIER__": "", "__SORTIE__": "karapps-installation",
                        "__ICONE_DESINSTALLATION__": "Lanceur\\karapps.ico"}.items():
        texte = texte.replace(cle, valeur)
    texte = texte.replace("DefaultDirName={sd}\\Karapps\\\n", "DefaultDirName={sd}\\Karapps\n")
    lignes = [texte, "[Types]", 'Name: "perso"; Description: "Choisir les applis"; Flags: iscustom', "",
              "[Components]",
              'Name: "lanceur"; Description: "Lanceur Karapps (obligatoire)"; Types: perso; Flags: fixed']
    for a in windows:
        lignes.append('Name: "%s"; Description: "%s — %s"' % (nom_composant(a["id"]), a["nom"], a.get("taille", "")))
    lignes += ["", "[Tasks]", 'Name: "bureau"; Description: "Créer le raccourci Karapps sur le Bureau"', "",
               "[Files]",
               'Source: "..\\lanceur\\*"; DestDir: "{app}\\Lanceur"; Excludes: "env,__pycache__,chemins.json"; '
               'Flags: recursesubdirs ignoreversion; Components: lanceur',
               'Source: "..\\docs\\catalogue.json"; DestDir: "{app}\\Lanceur"; Flags: ignoreversion; Components: lanceur',
               "", "[Icons]"]
    for groupe, tache in (("{userdesktop}", "; Tasks: bureau"), ("{userprograms}\\Karapps", "")):
        lignes.append('Name: "%s\\Karapps"; Filename: "{app}\\Lanceur\\env\\Scripts\\pythonw.exe"; '
                      'Parameters: """{app}\\Lanceur\\karapps.pyw"""; WorkingDir: "{app}\\Lanceur"; '
                      'IconFilename: "{app}\\Lanceur\\karapps.ico"%s' % (groupe, tache))
    lignes += ["", "[Run]",
               'Filename: "{cmd}"; Parameters: "/c ""{app}\\Lanceur\\installer-lanceur.bat"" auto"; '
               'StatusMsg: "Préparation du lanceur (Python)…"; Flags: waituntilterminated',
               'Filename: "{app}\\Lanceur\\env\\Scripts\\pythonw.exe"; Parameters: """{app}\\Lanceur\\karapps.pyw"""; '
               'WorkingDir: "{app}\\Lanceur"; Description: "Ouvrir Karapps"; Flags: postinstall nowait skipifsilent',
               "", "[UninstallDelete]", 'Type: filesandordirs; Name: "{app}\\Lanceur\\env"', "",
               "[Code]", "var PageTelechargement: TDownloadWizardPage;", "",
               "function SuiviTelechargement(const Url, FileName: String; const Progress, ProgressMax: Int64): Boolean;",
               "begin", "  Result := True;", "end;", "",
               "procedure InitializeWizard;", "begin",
               "  PageTelechargement := CreateDownloadPage('Téléchargement des applis', "
               "'Les installeurs des applis choisies sont téléchargés depuis GitHub…', @SuiviTelechargement);",
               "end;", "",
               "function NextButtonClick(CurPageID: Integer): Boolean;", "var Nombre: Integer;", "begin",
               "  Result := True;", "  if CurPageID <> wpReady then exit;", "  Nombre := 0;",
               "  PageTelechargement.Clear;"]
    for a in windows:
        lignes += ["  if WizardIsComponentSelected('%s') then begin" % nom_composant(a["id"]),
                   "    PageTelechargement.Add('https://github.com/%s/releases/latest/download/%s-installation.exe', "
                   "'%s-installation.exe', '');" % (catalogue["depot"], a["id"], a["id"]),
                   "    Nombre := Nombre + 1;", "  end;"]
    lignes += ["  if Nombre = 0 then exit;", "  PageTelechargement.Show;", "  try", "    try",
               "      PageTelechargement.Download;", "    except",
               "      SuppressibleMsgBox('Téléchargement impossible : ' + GetExceptionMessage, mbCriticalError, MB_OK, IDOK);",
               "      Result := False;", "    end;", "  finally", "    PageTelechargement.Hide;", "  end;", "end;", "",
               "procedure CurStepChanged(CurStep: TSetupStep);", "var Code: Integer;", "begin",
               "  if CurStep <> ssPostInstall then exit;"]
    for a in windows:
        parametres = "'/SILENT /SUPPRESSMSGBOXES'"
        if a["genre"] == "windows":
            parametres = "'/SILENT /SUPPRESSMSGBOXES /DIR=\"' + ExpandConstant('{app}\\%s') + '\"'" % a["id"]
        lignes += ["  if WizardIsComponentSelected('%s') then begin" % nom_composant(a["id"]),
                   "    WizardForm.StatusLabel.Caption := 'Installation de %s…';" % a["nom"].replace("'", "''"),
                   "    ShellExec('', ExpandConstant('{tmp}\\%s-installation.exe'), %s, '', SW_SHOW, "
                   "ewWaitUntilTerminated, Code);" % (a["id"], parametres), "  end;"]
    lignes += ["end;"]
    return "\n".join(lignes) + "\n"


def fabriquer_installeurs(catalogue, seulement=None):
    etape("Fabrication des installeurs")
    os.makedirs(INSTALLEURS, exist_ok=True)
    if os.path.isdir(BUILD):
        shutil.rmtree(BUILD)
    os.makedirs(BUILD)
    fichiers = []
    for appli in catalogue["applis"]:
        if appli["genre"] == "windows":
            chemin = os.path.join(INSTALLEURS, appli["id"] + ".iss")
            with open(chemin, "w", encoding="utf-8-sig") as f:
                f.write(iss_appli(appli))
            if not seulement or appli["id"] in seulement:
                fichiers.append(chemin)
    chemin = os.path.join(INSTALLEURS, "karapps.iss")
    with open(chemin, "w", encoding="utf-8-sig") as f:
        f.write(iss_karapps(catalogue))
    fichiers.append(chemin)
    for chemin in fichiers:
        lancer([ISCC, "/Q", chemin])
    for appli in catalogue["applis"]:
        if seulement and appli["id"] not in seulement:
            if appli["genre"] != "web":  # reprend l'installeur deja publie
                nom = appli["id"] + "-installation.exe"
                print("  reprise de " + nom, flush=True)
                urllib.request.urlretrieve("https://github.com/%s/releases/latest/download/%s"
                                           % (catalogue["depot"], nom), os.path.join(BUILD, nom))
        elif appli["genre"] == "windows-externe":
            lancer([ISCC, "/Q", "/DVersion=" + appli["version"], "/O" + BUILD, "/F" + appli["id"] + "-installation",
                    appli["script_inno"]])
    for nom in sorted(os.listdir(BUILD)):
        print("  %-40s %6.1f Mo" % (nom, os.path.getsize(os.path.join(BUILD, nom)) / 1e6))


# ------------------------------------------------------------------ 3. site
PAGE_PARTAGE = """<!DOCTYPE html>
<html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>__NOM__ — Karapps</title><meta name="description" content="__DESCRIPTION__">
<link rel="stylesheet" href="../style.css"></head>
<body><main class="partage">
<div class="icone" style="background:__COULEUR__">__ICONE__</div>
<h1>__NOM__</h1><p class="description">__DESCRIPTION__</p>
<p class="infos">Version __VERSION__ · __TAILLE__</p>
__ACTION__
<footer>Une appli <a href="../">Karapps</a></footer>
</main></body></html>
"""

ACTION_WINDOWS = """<a class="bouton" href="https://github.com/__DEPOT__/releases/latest/download/__ID__-installation.exe">Télécharger l'installeur pour Windows</a>
<div class="aide"><b>Installation</b><ol>
<li>Ouvre le fichier téléchargé « __ID__-installation.exe ».</li>
<li>Si Windows affiche « Windows a protégé votre ordinateur » : clique sur « Informations complémentaires », puis « Exécuter quand même » (l'appli n'est pas signée, c'est normal).</li>
<li>Choisis l'emplacement d'installation, puis suis les étapes.</li>
</ol>__EN_PLUS__</div>"""

ACTION_WEB = """<a class="bouton" href="app.html">Ouvrir l'appli</a>
<div class="aide">Rien à installer : l'appli fonctionne directement dans le navigateur (ordinateur conseillé).</div>"""


def generer_site(catalogue):
    etape("Génération du site")
    public = {"version_karapps": catalogue["version_karapps"], "depot": catalogue["depot"],
              "applis": [{k: v for k, v in a.items() if k in CHAMPS_PUBLICS} for a in catalogue["applis"]]}
    with open(os.path.join(DOCS, "catalogue.json"), "w", encoding="utf-8") as f:
        json.dump(public, f, ensure_ascii=False, indent=1)
    # La page d'accueil du site est la même interface que le lanceur (mode « site »)
    shutil.copyfile(os.path.join(RACINE, "lanceur", "interface.html"), os.path.join(DOCS, "index.html"))
    print("  accueil : %s/ (interface du lanceur)" % catalogue["site"])
    for appli in catalogue["applis"]:
        dossier = os.path.join(DOCS, appli["id"])
        os.makedirs(dossier, exist_ok=True)
        if appli["genre"] == "web":
            action = ACTION_WEB
        else:
            en_plus = ""
            if appli["id"] == "enleve-voix":
                en_plus = "<p>L'installation télécharge environ 3 Go (PyTorch) : compter 10 à 20 minutes.</p>"
            if appli["id"] == "telechargeur-videos":
                en_plus = ("<p>Pour le bouton Chrome : suivre le fichier LISEZ-MOI.txt installé avec l'appli "
                           "(partie 2).</p>")
            action = ACTION_WINDOWS.replace("__EN_PLUS__", en_plus)
        page = PAGE_PARTAGE.replace("__ACTION__", action)
        for cle, valeur in {"__NOM__": appli["nom"], "__DESCRIPTION__": appli["description"],
                            "__COULEUR__": appli["couleur"], "__ICONE__": appli["icone"],
                            "__VERSION__": appli["version"], "__TAILLE__": appli.get("taille", "navigateur"),
                            "__DEPOT__": catalogue["depot"], "__ID__": appli["id"]}.items():
            page = page.replace(cle, html.escape(valeur) if cle not in ("__DEPOT__", "__ID__") else valeur)
        with open(os.path.join(dossier, "index.html"), "w", encoding="utf-8") as f:
            f.write(page)
        print("  page de partage : %s/%s/" % (catalogue["site"], appli["id"]))
    open(os.path.join(DOCS, ".nojekyll"), "w").close()


# ------------------------------------------------------------------ 4. GitHub
def envoyer(catalogue, avec_installeurs):
    etape("Envoi sur GitHub")
    maintenant = datetime.datetime.now()
    lancer(["git", "add", "-A"])
    if subprocess.run(["git", "diff", "--cached", "--quiet"], cwd=RACINE).returncode != 0:
        lancer(["git", "commit", "-q", "-m", "Publication du " + maintenant.strftime("%d/%m/%Y %H:%M")])
    lancer(["git", "push", "-q", "origin", "main"])
    if avec_installeurs:
        etiquette = maintenant.strftime("v%Y.%m.%d-%H%M")
        notes = "Installeurs Karapps.\n\n" + "\n".join(
            "- %s %s" % (a["nom"], a["version"]) for a in catalogue["applis"] if a["genre"] != "web")
        lancer(["gh", "release", "create", etiquette, "--repo", catalogue["depot"], "--latest",
                "--title", "Karapps du " + maintenant.strftime("%d/%m/%Y %H:%M"), "--notes", notes]
               + [os.path.join(BUILD, n) for n in sorted(os.listdir(BUILD))])
    print("\nSite : %s (mis à jour en 1 à 2 minutes)" % catalogue["site"])


EXTENSIONS_INTERDITES = (".mp4", ".mp3", ".wav", ".mkv", ".webm", ".m4a", ".flac", ".mov", ".avi",
                         ".jpg", ".jpeg", ".png", ".log", ".kdbx")
TAILLE_MAX_MO = {"karash-boost-installation.exe": 120}  # les autres installeurs : 20 Mo maximum


def garde_fou_fichiers():
    """Refuse de publier si des fichiers personnels (vidéos, sons, photos) se sont glissés dans apps\\."""
    trouves = []
    for dossier, _, fichiers in os.walk(os.path.join(RACINE, "apps")):
        for nom in fichiers:
            if nom.lower().endswith(EXTENSIONS_INTERDITES) and "extension" not in dossier.split(os.sep)[-1:]:
                trouves.append(os.path.join(dossier, nom))
    if trouves:
        raise SystemExit("ARRÊT : fichiers personnels trouvés dans apps\\, rien n'est publié :\n  "
                         + "\n  ".join(trouves[:20]))


def garde_fou_tailles():
    for nom in os.listdir(BUILD):
        taille = os.path.getsize(os.path.join(BUILD, nom)) / 1e6
        if taille > TAILLE_MAX_MO.get(nom, 20):
            raise SystemExit("ARRÊT : %s fait %.0f Mo, c'est anormal. Rien n'est publié." % (nom, taille))


def main():
    arguments = sys.argv[1:]
    catalogue = lire_catalogue()
    seulement = None
    if "--seulement" in arguments:
        position = arguments.index("--seulement") + 1
        seulement = arguments[position].split(",") if position < len(arguments) else []
        inconnues = set(seulement) - {a["id"] for a in catalogue["applis"]}
        if not seulement or inconnues:
            raise SystemExit("--seulement : indiquer des applis du catalogue. Inconnu : " + ", ".join(inconnues))
    copier_applis(catalogue, seulement)
    garde_fou_fichiers()
    generer_site(catalogue)
    if not os.path.exists(os.path.join(DOCS, "coffre.json")):
        print("\nAttention : docs\\coffre.json n'existe pas encore. Lancer outils\\coffre.pyw pour choisir "
              "le mot de passe maître.")
    installeurs = "--site" not in arguments
    if installeurs:
        fabriquer_installeurs(catalogue, seulement)
        garde_fou_tailles()
    if "--local" not in arguments:
        envoyer(catalogue, installeurs)
    print("\nTerminé.")


if __name__ == "__main__":
    main()
