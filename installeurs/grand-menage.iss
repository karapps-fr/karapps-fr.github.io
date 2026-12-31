; Fichier généré par outils\publier.py : ne pas modifier à la main.
[Setup]
AppId=Karapps.grand-menage
AppName=Grand Ménage
AppVersion=1.0
AppVerName=Grand Ménage 1.0
AppPublisher=Karapps
AppPublisherURL=https://karapps-fr.github.io
DefaultDirName={sd}\Karapps\grand-menage
DisableDirPage=no
UsePreviousAppDir=yes
DefaultGroupName=Karapps
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\build
OutputBaseFilename=grand-menage-installation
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
Source: "..\apps\grand-menage\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{userdesktop}\Grand Ménage"; Filename: "{app}\Lancer-GrandMenage.bat"; WorkingDir: "{app}"; Tasks: bureau
Name: "{userprograms}\Karapps\Grand Ménage"; Filename: "{app}\Lancer-GrandMenage.bat"; WorkingDir: "{app}"

[Run]
Filename: "{app}\Lancer-GrandMenage.bat"; Parameters: ""; WorkingDir: "{app}"; Description: "Ouvrir Grand Ménage"; Flags: postinstall nowait skipifsilent shellexec

[UninstallDelete]
Type: filesandordirs; Name: "{app}\env"
Type: filesandordirs; Name: "{app}\__pycache__"
Type: filesandordirs; Name: "{app}\modeles"
