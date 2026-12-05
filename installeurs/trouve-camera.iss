; Fichier généré par outils\publier.py : ne pas modifier à la main.
[Setup]
AppId=Karapps.trouve-camera
AppName=Trouve Caméra
AppVersion=1.0
AppVerName=Trouve Caméra 1.0
AppPublisher=Karapps
AppPublisherURL=https://jbazin77.github.io/karapps
DefaultDirName={sd}\Karapps\trouve-camera
DisableDirPage=no
UsePreviousAppDir=yes
DefaultGroupName=Karapps
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\build
OutputBaseFilename=trouve-camera-installation
SetupIconFile=..\lanceur\karapps.ico
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"

[Tasks]
Name: "bureau"; Description: "Créer un raccourci sur le Bureau"

[Files]
Source: "..\apps\trouve-camera\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{userdesktop}\Trouve Caméra"; Filename: "{app}\Trouve Camera - Fenetre.bat"; WorkingDir: "{app}"; Tasks: bureau
Name: "{userprograms}\Karapps\Trouve Caméra"; Filename: "{app}\Trouve Camera - Fenetre.bat"; WorkingDir: "{app}"
Name: "{userprograms}\Karapps\Trouve Caméra (texte)"; Filename: "{app}\Trouve Camera - Texte.bat"; WorkingDir: "{app}"

[Run]
Filename: "{app}\Trouve Camera - Fenetre.bat"; Parameters: ""; WorkingDir: "{app}"; Description: "Ouvrir Trouve Caméra"; Flags: postinstall nowait skipifsilent shellexec

[UninstallDelete]
Type: filesandordirs; Name: "{app}\env"
Type: filesandordirs; Name: "{app}\__pycache__"
Type: filesandordirs; Name: "{app}\modeles"
