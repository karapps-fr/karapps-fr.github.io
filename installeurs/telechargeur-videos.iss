; Fichier généré par outils\publier.py : ne pas modifier à la main.
[Setup]
AppId=Karapps.telechargeur-videos
AppName=TÃ©lÃ©chargeur de vidÃ©os
AppVersion=1.2
AppVerName=TÃ©lÃ©chargeur de vidÃ©os 1.2
AppPublisher=Karapps
AppPublisherURL=https://karapps-fr.github.io
DefaultDirName={sd}\Karapps\telechargeur-videos
DisableDirPage=no
UsePreviousAppDir=yes
DefaultGroupName=Karapps
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\build
OutputBaseFilename=telechargeur-videos-installation
SetupIconFile=..\lanceur\karapps.ico
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"

[Tasks]
Name: "bureau"; Description: "Créer un raccourci sur le Bureau"
Name: "demarrage"; Description: "Lancer le service du bouton Chrome avec Windows"

[Files]
Source: "..\apps\telechargeur-videos\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{userdesktop}\TÃ©lÃ©chargeur de vidÃ©os"; Filename: "{app}\env\Scripts\pythonw.exe"; WorkingDir: "{app}"; IconFilename: "{sys}\shell32.dll"; IconIndex: 116; Parameters: """{app}\telechargeur.pyw"""; Tasks: bureau
Name: "{userprograms}\Karapps\TÃ©lÃ©chargeur de vidÃ©os"; Filename: "{app}\env\Scripts\pythonw.exe"; WorkingDir: "{app}"; IconFilename: "{sys}\shell32.dll"; IconIndex: 116; Parameters: """{app}\telechargeur.pyw"""
Name: "{userstartup}\Service TÃ©lÃ©chargeur de vidÃ©os"; Filename: "{app}\env\Scripts\pythonw.exe"; Parameters: """{app}\service.pyw"""; WorkingDir: "{app}"; Tasks: demarrage

[Run]
Filename: "{cmd}"; Parameters: "/c ""{app}\installer.bat"" auto"; WorkingDir: "{app}"; StatusMsg: "Installation des composants (Python, bibliothèques…). Cela peut prendre plusieurs minutes, la fenêtre noire se fermera toute seule."; Flags: waituntilterminated
Filename: "{app}\env\Scripts\pythonw.exe"; Parameters: """{app}\service.pyw"""; WorkingDir: "{app}"; Flags: nowait runhidden; Tasks: demarrage
Filename: "{app}\env\Scripts\pythonw.exe"; Parameters: """{app}\telechargeur.pyw"""; WorkingDir: "{app}"; Description: "Ouvrir TÃ©lÃ©chargeur de vidÃ©os"; Flags: postinstall nowait skipifsilent shellexec

[UninstallDelete]
Type: filesandordirs; Name: "{app}\env"
Type: filesandordirs; Name: "{app}\__pycache__"
Type: filesandordirs; Name: "{app}\modeles"
