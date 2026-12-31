; Fichier généré par outils\publier.py : ne pas modifier à la main.
[Setup]
AppId=Karapps.bac-a-sable
AppName=Bac à sable et VM
AppVersion=1.0
AppVerName=Bac à sable et VM 1.0
AppPublisher=Karapps
AppPublisherURL=https://karapps-fr.github.io
DefaultDirName={sd}\Karapps\bac-a-sable
DisableDirPage=no
UsePreviousAppDir=yes
DefaultGroupName=Karapps
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\build
OutputBaseFilename=bac-a-sable-installation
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
Source: "..\apps\bac-a-sable\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{userdesktop}\Bac à sable et VM"; Filename: "{app}\Lancer-Tout.bat"; WorkingDir: "{app}"; Tasks: bureau
Name: "{userprograms}\Karapps\Bac à sable et VM"; Filename: "{app}\Lancer-Tout.bat"; WorkingDir: "{app}"
Name: "{userprograms}\Karapps\Bac à sable"; Filename: "{app}\Lancer.bat"; WorkingDir: "{app}"
Name: "{userprograms}\Karapps\VM Hyper-V"; Filename: "{app}\Lancer-VM.bat"; WorkingDir: "{app}"

[Run]
Filename: "{app}\Lancer-Tout.bat"; Parameters: ""; WorkingDir: "{app}"; Description: "Ouvrir Bac à sable et VM"; Flags: postinstall nowait skipifsilent shellexec

[UninstallDelete]
Type: filesandordirs; Name: "{app}\env"
Type: filesandordirs; Name: "{app}\__pycache__"
Type: filesandordirs; Name: "{app}\modeles"
