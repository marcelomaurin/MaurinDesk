unit uDeskRemoteNotice;

{$mode objfpc}{$H+}{$codepage utf8}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, ExtCtrls, StdCtrls,
  {$IFDEF WINDOWS}
  Windows, LCLType,
  {$ENDIF}
  uDeskI18n;

type
  { Pequeno aviso no canto da tela quando houver acesso remoto por senha }
  TDeskRemoteNotice = class(TForm)
  private
    FPanel: TPanel;
    FDot: TPaintBox;
    FTitleLabel: TLabel;
    FIpLabel: TLabel;
    FCurrentIP: string;
    procedure DotPaint(Sender: TObject);
    procedure PositionAtCorner;
    procedure RefreshTexts;
  protected
    {$IFDEF WINDOWS}
    procedure CreateParams(var Params: TCreateParams); override;
    {$ENDIF}
  public
    constructor CreateNotice(AOwner: TComponent);
    procedure ShowNotice(const RemoteIP: string);
    procedure UpdateLanguage;
    procedure HideNotice;
  end;

implementation

uses
  Math;

{$IFDEF WINDOWS}
const
  DESK_WS_EX_NOACTIVATE = $08000000;

procedure TDeskRemoteNotice.CreateParams(var Params: TCreateParams);
begin
  inherited CreateParams(Params);
  Params.ExStyle := Params.ExStyle or WS_EX_TOOLWINDOW or DESK_WS_EX_NOACTIVATE or WS_EX_TOPMOST;
end;
{$ENDIF}

constructor TDeskRemoteNotice.CreateNotice(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
  BorderStyle := bsNone;
  FormStyle := fsStayOnTop;
  ShowInTaskbar := stNever;
  Position := poDesigned;
  Width := 330;
  Height := 58;
  Color := RGBToColor(24, 24, 37);
  Font.Name := 'Segoe UI';
  Font.Size := 9;

  FPanel := TPanel.Create(Self);
  FPanel.Parent := Self;
  FPanel.Align := alClient;
  FPanel.BevelOuter := bvRaised;
  FPanel.Color := RGBToColor(24, 24, 37);

  FDot := TPaintBox.Create(Self);
  FDot.Parent := FPanel;
  FDot.SetBounds(12, 13, 12, 12);
  FDot.OnPaint := @DotPaint;

  FTitleLabel := TLabel.Create(Self);
  FTitleLabel.Parent := FPanel;
  FTitleLabel.AutoSize := False;
  FTitleLabel.SetBounds(30, 9, 286, 20);
  FTitleLabel.Font.Name := 'Segoe UI';
  FTitleLabel.Font.Size := 9;
  FTitleLabel.Font.Style := [fsBold];
  FTitleLabel.Font.Color := clWhite;
  FTitleLabel.Transparent := True;

  FIpLabel := TLabel.Create(Self);
  FIpLabel.Parent := FPanel;
  FIpLabel.AutoSize := False;
  FIpLabel.SetBounds(30, 30, 286, 18);
  FIpLabel.Font.Name := 'Segoe UI';
  FIpLabel.Font.Size := 8;
  FIpLabel.Font.Color := RGBToColor(186, 194, 222);
  FIpLabel.Transparent := True;

  RefreshTexts;
end;

procedure TDeskRemoteNotice.DotPaint(Sender: TObject);
begin
  FDot.Canvas.Brush.Color := RGBToColor(24, 24, 37);
  FDot.Canvas.FillRect(0, 0, FDot.Width, FDot.Height);
  FDot.Canvas.Brush.Color := RGBToColor(34, 197, 94);
  FDot.Canvas.Pen.Color := RGBToColor(34, 197, 94);
  FDot.Canvas.Ellipse(1, 1, 11, 11);
end;

procedure TDeskRemoteNotice.RefreshTexts;
var
  IPText, TitleText, SubText: string;
  W1, W2, NewW: Integer;
begin
  IPText := Trim(FCurrentIP);
  if (IPText = '') or (LowerCase(IPText) = 'unknown') then
    case GetDeskLanguage of
      dlEnglish: IPText := 'unavailable';
      dlSpanish: IPText := 'no disponible';
    else
      IPText := 'indisponível';
    end;

  case GetDeskLanguage of
    dlEnglish: begin
      TitleText := 'Remote access logged in (password)';
      SubText := 'Remote IP: ' + IPText;
    end;
    dlSpanish: begin
      TitleText := 'Acceso remoto conectado (contraseña)';
      SubText := 'IP remota: ' + IPText;
    end;
  else
    TitleText := 'Alguém está logado remotamente';
    SubText := 'IP remoto: ' + IPText;
  end;

  FTitleLabel.Caption := TitleText;
  FIpLabel.Caption := SubText;

  Canvas.Font.Assign(FTitleLabel.Font);
  W1 := Canvas.TextWidth(TitleText);
  Canvas.Font.Assign(FIpLabel.Font);
  W2 := Canvas.TextWidth(SubText);
  NewW := Max(290, Max(W1, W2) + 48);
  if NewW > 460 then NewW := 460;
  Width := NewW;
  FTitleLabel.Width := Width - 42;
  FIpLabel.Width := Width - 42;
end;

procedure TDeskRemoteNotice.PositionAtCorner;
var
  Mon: TMonitor;
  WA: TRect;
begin
  Mon := Screen.PrimaryMonitor;
  if Mon = nil then Exit;
  WA := Mon.WorkareaRect;
  Left := WA.Right - Width - 16;
  Top := WA.Bottom - Height - 16;
end;

procedure TDeskRemoteNotice.ShowNotice(const RemoteIP: string);
begin
  FCurrentIP := RemoteIP;
  RefreshTexts;
  PositionAtCorner;
  if not Visible then begin
    {$IFDEF WINDOWS}
    HandleNeeded;
    ShowWindow(Handle, SW_SHOWNOACTIVATE);
    SetWindowPos(Handle, HWND_TOPMOST, Left, Top, Width, Height, SWP_NOACTIVATE or SWP_SHOWWINDOW);
    Visible := True;
    {$ELSE}
    Show;
    {$ENDIF}
  end else begin
    {$IFDEF WINDOWS}
    SetWindowPos(Handle, HWND_TOPMOST, Left, Top, Width, Height, SWP_NOACTIVATE);
    {$ENDIF}
  end;
  FDot.Invalidate;
end;

procedure TDeskRemoteNotice.UpdateLanguage;
begin
  RefreshTexts;
  if Visible then PositionAtCorner;
end;

procedure TDeskRemoteNotice.HideNotice;
begin
  FCurrentIP := '';
  if Visible then Hide;
end;

end.
