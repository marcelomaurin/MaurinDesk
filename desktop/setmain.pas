unit setmain;
{$mode objfpc}{$H+}{$codepage utf8}
interface
uses Classes, SysUtils, IniFiles;
type
  { Adaptacao do TSetMain usado nos projetos MaurinSoft. Identidade e tokens ficam fora deste arquivo. }
  TSetMain = class
  private FFilename: string;
  public
    ServerURL, Language, InstallDirectory: string;
    StreamPort, WindowWidth, WindowHeight: Integer;
    StartWithWindows, MinimizeToTray, AutoUpdate: Boolean;
    AllowRemoteAccess: Boolean;
    RemoteAccessPassword: string;
    constructor Create(const ConfigDirectory, LegacyFile: string);
    procedure Load;
    procedure Save;
    property Filename: string read FFilename;
  end;
implementation
{$IFDEF WINDOWS}
uses Windows;
type
  TSetDataBlob = record
    cbData: DWORD;
    pbData: PByte;
  end;
function SetCryptProtectData(var Input: TSetDataBlob; Description: PWideChar; Entropy: Pointer;
  Reserved, Prompt: Pointer; Flags: DWORD; var Output: TSetDataBlob): BOOL;
  stdcall; external 'crypt32.dll' name 'CryptProtectData';
function SetCryptUnprotectData(var Input: TSetDataBlob; Description: PWideChar; Entropy: Pointer;
  Reserved, Prompt: Pointer; Flags: DWORD; var Output: TSetDataBlob): BOOL;
  stdcall; external 'crypt32.dll' name 'CryptUnprotectData';

function BytesToHex(Data: PByte; Len: Integer): string;
var I: Integer;
begin
  Result := '';
  for I := 0 to Len - 1 do
    Result := Result + LowerCase(IntToHex(Data[I], 2));
end;

function HexToBytes(const Hex: string; out Bytes: TBytes): Boolean;
var I, Val: Integer;
begin
  Result := False;
  Bytes := nil;
  if (Hex = '') or ((Length(Hex) mod 2) <> 0) then Exit;
  SetLength(Bytes, Length(Hex) div 2);
  for I := 0 to High(Bytes) do begin
    if not TryStrToInt('$' + Copy(Hex, I * 2 + 1, 2), Val) then Exit;
    Bytes[I] := Byte(Val);
  end;
  Result := True;
end;

function ProtectSecretHex(const Value: string): string;
var A, B: TSetDataBlob;
begin
  Result := '';
  if Value = '' then Exit;
  A.cbData := Length(Value);
  A.pbData := PByte(PAnsiChar(AnsiString(Value)));
  FillChar(B, SizeOf(B), 0);
  if not SetCryptProtectData(A, nil, nil, nil, nil, 1, B) then Exit;
  try
    Result := BytesToHex(B.pbData, Integer(B.cbData));
  finally
    LocalFree(HLOCAL(B.pbData));
  end;
end;

function UnprotectSecretHex(const Hex: string): string;
var A, B: TSetDataBlob; Bytes: TBytes;
begin
  Result := '';
  if not HexToBytes(Trim(Hex), Bytes) then Exit;
  A.cbData := Length(Bytes);
  A.pbData := @Bytes[0];
  FillChar(B, SizeOf(B), 0);
  if not SetCryptUnprotectData(A, nil, nil, nil, nil, 1, B) then Exit;
  try
    SetLength(Result, B.cbData);
    if B.cbData > 0 then Move(B.pbData^, Result[1], B.cbData);
  finally
    LocalFree(HLOCAL(B.pbData));
  end;
end;
{$ELSE}
function ProtectSecretHex(const Value: string): string; begin Result := Value; end;
function UnprotectSecretHex(const Hex: string): string; begin Result := Hex; end;
{$ENDIF}
constructor TSetMain.Create(const ConfigDirectory, LegacyFile: string);
var Legacy, Dest: TFileStream;
begin
  ForceDirectories(ConfigDirectory);
  FFilename := IncludeTrailingPathDelimiter(ConfigDirectory)+'Setmain.cfg';
  if not FileExists(FFilename) and FileExists(LegacyFile) then begin
    Legacy := TFileStream.Create(LegacyFile,fmOpenRead or fmShareDenyWrite);
    try Dest := TFileStream.Create(FFilename,fmCreate); try Dest.CopyFrom(Legacy,0); finally Dest.Free; end;
    finally Legacy.Free; end;
  end;
  Load;
end;
procedure TSetMain.Load;
var Ini: TIniFile;
begin
  Ini := TIniFile.Create(FFilename);
  try
    ServerURL := Ini.ReadString('Server','URL','https://maurinsoft.com.br/MaurinDesk/api');
    StreamPort := Ini.ReadInteger('Network','Port',7071);
    Language := Ini.ReadString('General','Language','pt');
    StartWithWindows := Ini.ReadBool('General','StartWithWindows',False);
    MinimizeToTray := Ini.ReadBool('General','MinimizeToTray',True);
    AutoUpdate := Ini.ReadBool('Updates','Automatic',True);
    InstallDirectory := Ini.ReadString('Installation','Directory','');
    WindowWidth := Ini.ReadInteger('Window','Width',1220); WindowHeight := Ini.ReadInteger('Window','Height',840);
    AllowRemoteAccess := Ini.ReadBool('RemoteAccess','AllowRemoteAccess',False);
    RemoteAccessPassword := UnprotectSecretHex(Ini.ReadString('RemoteAccess','PasswordProtected',''));
    if RemoteAccessPassword = '' then AllowRemoteAccess := False;
  finally Ini.Free; end;
end;
procedure TSetMain.Save;
var Ini: TMemIniFile;
begin
  Ini := TMemIniFile.Create(FFilename);
  try
    Ini.WriteString('Server','URL',ServerURL); Ini.WriteInteger('Network','Port',StreamPort);
    Ini.WriteString('General','Language',Language);
    Ini.WriteBool('General','StartWithWindows',StartWithWindows);
    Ini.WriteBool('General','MinimizeToTray',MinimizeToTray);
    Ini.WriteBool('Updates','Automatic',AutoUpdate);
    Ini.WriteString('Installation','Directory',InstallDirectory);
    Ini.WriteInteger('Window','Width',WindowWidth); Ini.WriteInteger('Window','Height',WindowHeight);
    Ini.WriteBool('RemoteAccess','AllowRemoteAccess',AllowRemoteAccess and (Trim(RemoteAccessPassword)<>''));
    Ini.WriteString('RemoteAccess','PasswordProtected',ProtectSecretHex(RemoteAccessPassword));
    Ini.UpdateFile;
  finally Ini.Free; end;
end;
end.
