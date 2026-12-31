; Fichier généré par outils\publier.py : ne pas modifier à la main.
[Setup]
AppId=Karapps
AppName=Karapps
AppVersion=2.1
AppVerName=Karapps 2.1
AppPublisher=Karapps
AppPublisherURL=https://karapps-fr.github.io
DefaultDirName={sd}\Karapps
DisableDirPage=no
UsePreviousAppDir=yes
DefaultGroupName=Karapps
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\build
OutputBaseFilename=karapps-installation
SetupIconFile=..\lanceur\karapps.ico
UninstallDisplayIcon={app}\Lanceur\karapps.ico
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"

[Types]
Name: "perso"; Description: "Choisir les applis"; Flags: iscustom

[Components]
Name: "lanceur"; Description: "Lanceur Karapps (obligatoire)"; Types: perso; Flags: fixed
Name: "telechargeur_videos"; Description: "Téléchargeur de vidéos — environ 300 Mo une fois installé"
Name: "enleve_voix"; Description: "Enlève voix — environ 4 Go une fois installé (PyTorch)"
Name: "trouve_camera"; Description: "Trouve Caméra — moins de 1 Mo"
Name: "karash_boost"; Description: "Karash Boost — environ 70 Mo"
Name: "maison_3d"; Description: "Maison 3D — environ 20 Mo une fois installé"
Name: "bac_a_sable"; Description: "Bac à sable et VM — moins de 1 Mo"
Name: "grand_menage"; Description: "Grand Ménage — moins de 1 Mo"
Name: "mon_coffre"; Description: "Mon Coffre — environ 60 Mo une fois installé"

[Tasks]
Name: "bureau"; Description: "Créer le raccourci Karapps sur le Bureau"

[Files]
Source: "..\lanceur\*"; DestDir: "{app}\Lanceur"; Excludes: "env,__pycache__,chemins.json"; Flags: recursesubdirs ignoreversion; Components: lanceur
Source: "..\docs\catalogue.json"; DestDir: "{app}\Lanceur"; Flags: ignoreversion; Components: lanceur

[Icons]
Name: "{userdesktop}\Karapps"; Filename: "{app}\Lanceur\env\Scripts\pythonw.exe"; Parameters: """{app}\Lanceur\karapps.pyw"""; WorkingDir: "{app}\Lanceur"; IconFilename: "{app}\Lanceur\karapps.ico"; Tasks: bureau
Name: "{userprograms}\Karapps\Karapps"; Filename: "{app}\Lanceur\env\Scripts\pythonw.exe"; Parameters: """{app}\Lanceur\karapps.pyw"""; WorkingDir: "{app}\Lanceur"; IconFilename: "{app}\Lanceur\karapps.ico"

[Run]
Filename: "{cmd}"; Parameters: "/c ""{app}\Lanceur\installer-lanceur.bat"" auto"; StatusMsg: "Préparation du lanceur (Python)…"; Flags: waituntilterminated
Filename: "{app}\Lanceur\env\Scripts\pythonw.exe"; Parameters: """{app}\Lanceur\karapps.pyw"""; WorkingDir: "{app}\Lanceur"; Description: "Ouvrir Karapps"; Flags: postinstall nowait skipifsilent

[UninstallDelete]
Type: filesandordirs; Name: "{app}\Lanceur\env"

[Code]
var PageTelechargement: TDownloadWizardPage;

function SuiviTelechargement(const Url, FileName: String; const Progress, ProgressMax: Int64): Boolean;
begin
  Result := True;
end;

procedure InitializeWizard;
begin
  PageTelechargement := CreateDownloadPage('Téléchargement des applis', 'Les installeurs des applis choisies sont téléchargés depuis GitHub…', @SuiviTelechargement);
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var Nombre: Integer;
begin
  Result := True;
  if CurPageID <> wpReady then exit;
  Nombre := 0;
  PageTelechargement.Clear;
  if WizardIsComponentSelected('telechargeur_videos') then begin
    PageTelechargement.Add('https://github.com/karapps-fr/karapps-fr.github.io/releases/latest/download/telechargeur-videos-installation.exe', 'telechargeur-videos-installation.exe', '');
    Nombre := Nombre + 1;
  end;
  if WizardIsComponentSelected('enleve_voix') then begin
    PageTelechargement.Add('https://github.com/karapps-fr/karapps-fr.github.io/releases/latest/download/enleve-voix-installation.exe', 'enleve-voix-installation.exe', '');
    Nombre := Nombre + 1;
  end;
  if WizardIsComponentSelected('trouve_camera') then begin
    PageTelechargement.Add('https://github.com/karapps-fr/karapps-fr.github.io/releases/latest/download/trouve-camera-installation.exe', 'trouve-camera-installation.exe', '');
    Nombre := Nombre + 1;
  end;
  if WizardIsComponentSelected('karash_boost') then begin
    PageTelechargement.Add('https://github.com/karapps-fr/karapps-fr.github.io/releases/latest/download/karash-boost-installation.exe', 'karash-boost-installation.exe', '');
    Nombre := Nombre + 1;
  end;
  if WizardIsComponentSelected('maison_3d') then begin
    PageTelechargement.Add('https://github.com/karapps-fr/karapps-fr.github.io/releases/latest/download/maison-3d-installation.exe', 'maison-3d-installation.exe', '');
    Nombre := Nombre + 1;
  end;
  if WizardIsComponentSelected('bac_a_sable') then begin
    PageTelechargement.Add('https://github.com/karapps-fr/karapps-fr.github.io/releases/latest/download/bac-a-sable-installation.exe', 'bac-a-sable-installation.exe', '');
    Nombre := Nombre + 1;
  end;
  if WizardIsComponentSelected('grand_menage') then begin
    PageTelechargement.Add('https://github.com/karapps-fr/karapps-fr.github.io/releases/latest/download/grand-menage-installation.exe', 'grand-menage-installation.exe', '');
    Nombre := Nombre + 1;
  end;
  if WizardIsComponentSelected('mon_coffre') then begin
    PageTelechargement.Add('https://github.com/karapps-fr/karapps-fr.github.io/releases/latest/download/mon-coffre-installation.exe', 'mon-coffre-installation.exe', '');
    Nombre := Nombre + 1;
  end;
  if Nombre = 0 then exit;
  PageTelechargement.Show;
  try
    try
      PageTelechargement.Download;
    except
      SuppressibleMsgBox('Téléchargement impossible : ' + GetExceptionMessage, mbCriticalError, MB_OK, IDOK);
      Result := False;
    end;
  finally
    PageTelechargement.Hide;
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var Code: Integer;
begin
  if CurStep <> ssPostInstall then exit;
  if WizardIsComponentSelected('telechargeur_videos') then begin
    WizardForm.StatusLabel.Caption := 'Installation de Téléchargeur de vidéos…';
    ShellExec('', ExpandConstant('{tmp}\telechargeur-videos-installation.exe'), '/SILENT /SUPPRESSMSGBOXES /DIR="' + ExpandConstant('{app}\telechargeur-videos') + '"', '', SW_SHOW, ewWaitUntilTerminated, Code);
  end;
  if WizardIsComponentSelected('enleve_voix') then begin
    WizardForm.StatusLabel.Caption := 'Installation de Enlève voix…';
    ShellExec('', ExpandConstant('{tmp}\enleve-voix-installation.exe'), '/SILENT /SUPPRESSMSGBOXES /DIR="' + ExpandConstant('{app}\enleve-voix') + '"', '', SW_SHOW, ewWaitUntilTerminated, Code);
  end;
  if WizardIsComponentSelected('trouve_camera') then begin
    WizardForm.StatusLabel.Caption := 'Installation de Trouve Caméra…';
    ShellExec('', ExpandConstant('{tmp}\trouve-camera-installation.exe'), '/SILENT /SUPPRESSMSGBOXES /DIR="' + ExpandConstant('{app}\trouve-camera') + '"', '', SW_SHOW, ewWaitUntilTerminated, Code);
  end;
  if WizardIsComponentSelected('karash_boost') then begin
    WizardForm.StatusLabel.Caption := 'Installation de Karash Boost…';
    ShellExec('', ExpandConstant('{tmp}\karash-boost-installation.exe'), '/SILENT /SUPPRESSMSGBOXES', '', SW_SHOW, ewWaitUntilTerminated, Code);
  end;
  if WizardIsComponentSelected('maison_3d') then begin
    WizardForm.StatusLabel.Caption := 'Installation de Maison 3D…';
    ShellExec('', ExpandConstant('{tmp}\maison-3d-installation.exe'), '/SILENT /SUPPRESSMSGBOXES /DIR="' + ExpandConstant('{app}\maison-3d') + '"', '', SW_SHOW, ewWaitUntilTerminated, Code);
  end;
  if WizardIsComponentSelected('bac_a_sable') then begin
    WizardForm.StatusLabel.Caption := 'Installation de Bac à sable et VM…';
    ShellExec('', ExpandConstant('{tmp}\bac-a-sable-installation.exe'), '/SILENT /SUPPRESSMSGBOXES /DIR="' + ExpandConstant('{app}\bac-a-sable') + '"', '', SW_SHOW, ewWaitUntilTerminated, Code);
  end;
  if WizardIsComponentSelected('grand_menage') then begin
    WizardForm.StatusLabel.Caption := 'Installation de Grand Ménage…';
    ShellExec('', ExpandConstant('{tmp}\grand-menage-installation.exe'), '/SILENT /SUPPRESSMSGBOXES /DIR="' + ExpandConstant('{app}\grand-menage') + '"', '', SW_SHOW, ewWaitUntilTerminated, Code);
  end;
  if WizardIsComponentSelected('mon_coffre') then begin
    WizardForm.StatusLabel.Caption := 'Installation de Mon Coffre…';
    ShellExec('', ExpandConstant('{tmp}\mon-coffre-installation.exe'), '/SILENT /SUPPRESSMSGBOXES /DIR="' + ExpandConstant('{app}\mon-coffre') + '"', '', SW_SHOW, ewWaitUntilTerminated, Code);
  end;
end;
