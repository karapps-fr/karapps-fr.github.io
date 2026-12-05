; Fichier généré par outils\publier.py : ne pas modifier à la main.
[Setup]
AppId=Karapps.enleve-voix
AppName=Enlève voix
AppVersion=1.0
AppVerName=Enlève voix 1.0
AppPublisher=Karapps
AppPublisherURL=https://jbazin77.github.io/karapps
DefaultDirName={sd}\Karapps\enleve-voix
DisableDirPage=no
UsePreviousAppDir=yes
DefaultGroupName=Karapps
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\build
OutputBaseFilename=enleve-voix-installation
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
Source: "..\apps\enleve-voix\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{userdesktop}\Enlève voix"; Filename: "{app}\env\Scripts\pythonw.exe"; WorkingDir: "{app}"; IconFilename: "{sys}\shell32.dll"; IconIndex: 168; Parameters: """{app}\enleve_voix.pyw"""; Tasks: bureau
Name: "{userprograms}\Karapps\Enlève voix"; Filename: "{app}\env\Scripts\pythonw.exe"; WorkingDir: "{app}"; IconFilename: "{sys}\shell32.dll"; IconIndex: 168; Parameters: """{app}\enleve_voix.pyw"""

[Run]
Filename: "{cmd}"; Parameters: "/c ""{app}\installer.bat"" auto"; WorkingDir: "{app}"; StatusMsg: "Installation des composants (Python, bibliothèques…). Cela peut prendre plusieurs minutes, la fenêtre noire se fermera toute seule."; Flags: waituntilterminated
Filename: "{app}\env\Scripts\pythonw.exe"; Parameters: """{app}\enleve_voix.pyw"""; WorkingDir: "{app}"; Description: "Ouvrir Enlève voix"; Flags: postinstall nowait skipifsilent shellexec

[UninstallDelete]
Type: filesandordirs; Name: "{app}\env"
Type: filesandordirs; Name: "{app}\__pycache__"
Type: filesandordirs; Name: "{app}\modeles"
