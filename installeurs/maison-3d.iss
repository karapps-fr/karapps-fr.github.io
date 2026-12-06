; Fichier généré par outils\publier.py : ne pas modifier à la main.
[Setup]
AppId=Karapps.maison-3d
AppName=Maison 3D
AppVersion=2.0.1
AppVerName=Maison 3D 2.0.1
AppPublisher=Karapps
AppPublisherURL=https://karapps-fr.github.io
DefaultDirName={sd}\Karapps\maison-3d
DisableDirPage=no
UsePreviousAppDir=yes
DefaultGroupName=Karapps
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\build
OutputBaseFilename=maison-3d-installation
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
Source: "..\apps\maison-3d\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{userdesktop}\Maison 3D"; Filename: "{app}\Maison3D.exe"; WorkingDir: "{app}"; Tasks: bureau
Name: "{userprograms}\Karapps\Maison 3D"; Filename: "{app}\Maison3D.exe"; WorkingDir: "{app}"

[Run]
Filename: "{app}\Maison3D.exe"; Parameters: ""; WorkingDir: "{app}"; Description: "Ouvrir Maison 3D"; Flags: postinstall nowait skipifsilent shellexec

[UninstallDelete]
Type: filesandordirs; Name: "{app}\env"
Type: filesandordirs; Name: "{app}\__pycache__"
Type: filesandordirs; Name: "{app}\modeles"
