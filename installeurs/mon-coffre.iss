; Fichier généré par outils\publier.py : ne pas modifier à la main.
[Setup]
AppId=Karapps.mon-coffre
AppName=Mon Coffre
AppVersion=1.0
AppVerName=Mon Coffre 1.0
AppPublisher=Karapps
AppPublisherURL=https://karapps-fr.github.io
DefaultDirName={sd}\Karapps\mon-coffre
DisableDirPage=no
UsePreviousAppDir=yes
DefaultGroupName=Karapps
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\build
OutputBaseFilename=mon-coffre-installation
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
Source: "..\apps\mon-coffre\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{userdesktop}\Mon Coffre"; Filename: "{app}\env\Scripts\pythonw.exe"; WorkingDir: "{app}"; IconFilename: "{sys}\shell32.dll"; IconIndex: 47; Parameters: """{app}\mon_coffre.pyw"""; Tasks: bureau
Name: "{userprograms}\Karapps\Mon Coffre"; Filename: "{app}\env\Scripts\pythonw.exe"; WorkingDir: "{app}"; IconFilename: "{sys}\shell32.dll"; IconIndex: 47; Parameters: """{app}\mon_coffre.pyw"""

[Run]
Filename: "{cmd}"; Parameters: "/c ""{app}\installer.bat"" auto"; WorkingDir: "{app}"; StatusMsg: "Installation des composants (Python, bibliothèques…). Cela peut prendre plusieurs minutes, la fenêtre noire se fermera toute seule."; Flags: waituntilterminated
Filename: "{app}\env\Scripts\pythonw.exe"; Parameters: """{app}\mon_coffre.pyw"""; WorkingDir: "{app}"; Description: "Ouvrir Mon Coffre"; Flags: postinstall nowait skipifsilent shellexec

[UninstallDelete]
Type: filesandordirs; Name: "{app}\env"
Type: filesandordirs; Name: "{app}\__pycache__"
Type: filesandordirs; Name: "{app}\modeles"
