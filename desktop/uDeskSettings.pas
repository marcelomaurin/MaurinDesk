unit uDeskSettings;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Forms, setmain;
function EditDeskSettings(Settings: TSetMain): Boolean;
procedure RenderSettingsPreview(Settings: TSetMain; const Filename: string);
implementation
uses Classes, SysUtils, Controls, StdCtrls, ExtCtrls, Dialogs, Graphics, uDeskUI, uDeskInstall, uDeskI18n;
type
  TDeskSettingsForm = class(TForm)
  private
    FSettings: TSetMain;
    FURL, FPort, FRemotePassword: TEdit;
    FLanguage: TComboBox;
    FStartup, FTray, FUpdates, FAllowRemoteAccess: TCheckBox;
    FBtnTogglePassword: TDeskButton;
    FInstallation: TLabel;
    FPasswordVisible: Boolean;
    function L(const PT, EN, ES: string): string;
    procedure TogglePasswordClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
    procedure InstallClick(Sender: TObject);
    procedure CancelClick(Sender: TObject);
  public constructor CreateSettings(Settings: TSetMain);
  end;

function TDeskSettingsForm.L(const PT, EN, ES: string): string;
begin
  case StrToDeskLang(FSettings.Language) of
    dlEnglish: Result := EN;
    dlSpanish: Result := ES;
  else
    Result := PT;
  end;
end;

constructor TDeskSettingsForm.CreateSettings(Settings: TSetMain);
  procedure LabelAt(const Text: string; X,Y,W,H,Size: Integer; Bold: Boolean = False);
  var Lbl: TLabel;
  begin Lbl := TLabel.Create(Self); Lbl.Parent := Self; Lbl.SetBounds(X,Y,W,H); Lbl.AutoSize := False; Lbl.Caption := Text;
    Lbl.Font.Size := Size; Lbl.Font.Color := RGBToColor(44,53,69); if Bold then Lbl.Font.Style := [fsBold]; end;
  function CheckAt(const Text: string; Y: Integer; Checked: Boolean): TCheckBox;
  begin Result := TCheckBox.Create(Self); Result.Parent := Self; Result.SetBounds(28,Y,550,24); Result.Caption := Text; Result.Checked := Checked; end;
var Btn: TDeskButton;
begin
  inherited CreateNew(nil); FSettings := Settings;
  Caption := L('Configurações do MaurinDesk', 'MaurinDesk Settings', 'Configuración de MaurinDesk');
  Position := poScreenCenter; BorderStyle := bsDialog; ClientWidth := 610; ClientHeight := 672;
  Font.Name := 'Segoe UI'; Font.Size := 10; Color := RGBToColor(248,249,252);
  LabelAt(L('Configurações', 'Settings', 'Configuración'),28,20,550,34,22,True);
  LabelAt(L('Inicialização e comportamento', 'Startup & behavior', 'Inicio y comportamiento'),28,66,550,24,12,True);
  FStartup := CheckAt(L('Iniciar com o Windows, na área do relógio', 'Start with Windows in the system tray', 'Iniciar con Windows en la bandeja del sistema'),96,Settings.StartWithWindows);
  FTray := CheckAt(L('Continuar na área do relógio ao fechar a janela', 'Keep running in the system tray when closed', 'Seguir en la bandeja del sistema al cerrar la ventana'),126,Settings.MinimizeToTray);
  FUpdates := CheckAt(L('Baixar e instalar novas versões automaticamente', 'Download and install updates automatically', 'Descargar e instalar nuevas versiones automáticamente'),156,Settings.AutoUpdate);

  LabelAt(L('Acesso remoto por senha', 'Password remote access', 'Acceso remoto por contraseña'),28,196,550,24,12,True);
  FAllowRemoteAccess := CheckAt(
    L('Permitir acesso remoto com senha (sem confirmação na tela)',
      'Allow remote access with password (no on-screen confirmation)',
      'Permitir acceso remoto con contraseña (sin confirmación en pantalla)'),
    226, Settings.AllowRemoteAccess);
  LabelAt(L('Senha de acesso remoto', 'Remote access password', 'Contraseña de acceso remoto'),28,258,420,20,9);
  FRemotePassword := TEdit.Create(Self); FRemotePassword.Parent := Self; FRemotePassword.SetBounds(28,280,434,30);
  FRemotePassword.PasswordChar := '*'; FRemotePassword.MaxLength := 128; FRemotePassword.Text := Settings.RemoteAccessPassword;
  FPasswordVisible := False;
  FBtnTogglePassword := TDeskButton.Create(Self); FBtnTogglePassword.Parent := Self; FBtnTogglePassword.SetBounds(472,280,106,30);
  FBtnTogglePassword.Caption := L('Mostrar', 'Show', 'Mostrar'); FBtnTogglePassword.OnClick := @TogglePasswordClick;

  LabelAt(L('Conexão e idioma', 'Connection & language', 'Conexión e idioma'),28,326,550,24,12,True);
  LabelAt(L('Servidor HTTPS', 'HTTPS Server', 'Servidor HTTPS'),28,356,400,20,9);
  FURL := TEdit.Create(Self); FURL.Parent := Self; FURL.SetBounds(28,378,550,30); FURL.Text := Settings.ServerURL;
  LabelAt(L('Porta P2P', 'P2P Port', 'Puerto P2P'),28,418,150,20,9); LabelAt(L('Idioma', 'Language', 'Idioma'),220,418,220,20,9);
  FPort := TEdit.Create(Self); FPort.Parent := Self; FPort.SetBounds(28,440,150,30); FPort.Text := IntToStr(Settings.StreamPort);
  FLanguage := TComboBox.Create(Self); FLanguage.Parent := Self; FLanguage.SetBounds(220,440,220,30); FLanguage.Style := csDropDownList;
  FLanguage.Items.Add('Português'); FLanguage.Items.Add('English'); FLanguage.Items.Add('Español'); FLanguage.ItemIndex := 0;
  if Settings.Language='en' then FLanguage.ItemIndex := 1 else if Settings.Language='es' then FLanguage.ItemIndex := 2;

  Btn := TDeskButton.Create(Self); Btn.Parent := Self; Btn.SetBounds(28,492,220,38);
  Btn.Caption := L('Instalar neste computador', 'Install on this computer', 'Instalar en este equipo'); Btn.OnClick := @InstallClick;
  FInstallation := TLabel.Create(Self); FInstallation.Parent := Self; FInstallation.AutoSize := False; FInstallation.WordWrap := True;
  FInstallation.SetBounds(28,538,550,40); FInstallation.Font.Size := 9;
  FInstallation.Caption := L('Copia o MaurinDesk para a pasta do usuário e cria um atalho no menu Iniciar.',
    'Copies MaurinDesk to the user folder and creates a Start Menu shortcut.',
    'Copia MaurinDesk a la carpeta de usuario y crea un acceso directo en el menú Inicio.');
  if Settings.InstallDirectory<>'' then FInstallation.Caption := L('Instalado em: ', 'Installed at: ', 'Instalado en: ')+Settings.InstallDirectory;

  Btn := TDeskButton.Create(Self); Btn.Parent := Self; Btn.SetBounds(300,612,130,40);
  Btn.Caption := L('Cancelar', 'Cancel', 'Cancelar'); Btn.OnClick := @CancelClick;
  Btn := TDeskButton.Create(Self); Btn.Parent := Self; Btn.SetBounds(446,612,132,40);
  Btn.Caption := L('Salvar', 'Save', 'Guardar'); Btn.Primary := True; Btn.OnClick := @SaveClick;
end;

procedure TDeskSettingsForm.TogglePasswordClick(Sender: TObject);
begin
  FPasswordVisible := not FPasswordVisible;
  if FPasswordVisible then begin
    FRemotePassword.PasswordChar := #0;
    FBtnTogglePassword.Caption := L('Ocultar', 'Hide', 'Ocultar');
  end else begin
    FRemotePassword.PasswordChar := '*';
    FBtnTogglePassword.Caption := L('Mostrar', 'Show', 'Mostrar');
  end;
end;

procedure TDeskSettingsForm.CancelClick(Sender: TObject);
begin ModalResult := mrCancel; end;
procedure TDeskSettingsForm.InstallClick(Sender: TObject);
var Exe: string;
begin
  try Exe := InstallMaurinDesk; FSettings.InstallDirectory := ExtractFileDir(Exe); FSettings.Save;
    if FSettings.StartWithWindows then ConfigureWindowsStartup(True,Exe);
    FInstallation.Caption := L('Instalado em: ', 'Installed at: ', 'Instalado en: ')+FSettings.InstallDirectory;
  except on E: Exception do ShowMessage(E.Message); end;
end;
procedure TDeskSettingsForm.SaveClick(Sender: TObject);
var Port: Integer; URL, Exe, Pw: string;
begin
  URL := Trim(FURL.Text);
  if (Copy(LowerCase(URL),1,8)<>'https://') or (Pos('?',URL)>0) or (Pos('#',URL)>0) then begin
    ShowMessage(L('Informe um endereço HTTPS válido.', 'Enter a valid HTTPS URL.', 'Ingrese una dirección HTTPS válida.')); Exit;
  end;
  if not TryStrToInt(FPort.Text,Port) or (Port<1024) or (Port>65535) then begin
    ShowMessage(L('Informe uma porta entre 1024 e 65535.', 'Enter a port between 1024 and 65535.', 'Ingrese un puerto entre 1024 y 65535.')); Exit;
  end;
  Pw := FRemotePassword.Text;
  if FAllowRemoteAccess.Checked and (Trim(Pw) = '') then begin
    ShowMessage(L('Informe uma senha de acesso remoto antes de permitir o acesso remoto.',
      'Enter a remote access password before enabling remote access.',
      'Ingrese una contraseña de acceso remoto antes de permitir el acceso remoto.'));
    FRemotePassword.SetFocus;
    Exit;
  end;
  try
    Exe := ParamStr(0); if FSettings.InstallDirectory<>'' then Exe := IncludeTrailingPathDelimiter(FSettings.InstallDirectory)+'MaurinDesk.exe';
    if FStartup.Checked and not FileExists(Exe) then raise Exception.Create(L('Instale o aplicativo antes de ativar a inicialização',
      'Install the application before enabling startup', 'Instale la aplicación antes de activar el inicio automático'));
    ConfigureWindowsStartup(FStartup.Checked,Exe);
    FSettings.ServerURL := ExcludeTrailingPathDelimiter(URL); FSettings.StreamPort := Port;
    FSettings.StartWithWindows := FStartup.Checked; FSettings.MinimizeToTray := FTray.Checked; FSettings.AutoUpdate := FUpdates.Checked;
    FSettings.AllowRemoteAccess := FAllowRemoteAccess.Checked;
    FSettings.RemoteAccessPassword := Pw;
    case FLanguage.ItemIndex of 1: FSettings.Language := 'en'; 2: FSettings.Language := 'es'; else FSettings.Language := 'pt'; end;
    FSettings.Save; ModalResult := mrOK;
  except on E: Exception do ShowMessage(E.Message); end;
end;
function EditDeskSettings(Settings: TSetMain): Boolean;
var Form: TDeskSettingsForm;
begin Form := TDeskSettingsForm.CreateSettings(Settings); try Result := Form.ShowModal=mrOK; finally Form.Free; end; end;
procedure RenderSettingsPreview(Settings: TSetMain; const Filename: string);
var Form: TDeskSettingsForm; Bitmap: TBitmap; PNG: TPortableNetworkGraphic;
begin
  Form:=TDeskSettingsForm.CreateSettings(Settings); Bitmap:=TBitmap.Create; PNG:=TPortableNetworkGraphic.Create;
  try Form.Show; Application.ProcessMessages; Bitmap.SetSize(Form.Width,Form.Height);
    Form.PaintTo(Bitmap.Canvas,0,0); PNG.Assign(Bitmap); PNG.SaveToFile(Filename);
  finally PNG.Free; Bitmap.Free; Form.Free; end;
end;
end.
