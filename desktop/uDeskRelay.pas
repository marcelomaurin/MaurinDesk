unit uDeskRelay;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Graphics, base64, fpjson,
  uScreenCapture, uDeskHTTP;

type
  TRelayLogEvent = procedure(Sender: TObject; const Msg: string) of object;
  TRelayFrameEvent = procedure(Sender: TObject; FrameBmp: Graphics.TBitmap; FrameId: Cardinal) of object;
  TRelayMonitorInfoEvent = procedure(Sender: TObject; MonitorCount, ActiveMonitor: Integer) of object;

  TDeskRelayHostInputThread = class(TThread)
  private
    FAPIURL, FToken, FSessionId: string;
    FAllowLocal, FRunning: Boolean;
    FOnLog: TRelayLogEvent;
    FSyncMsg: string;
    procedure Log(const S: string);
    procedure DoSyncLog;
  protected
    procedure Execute; override;
  public
    constructor Create(const APIURL, Token, SessionId: string; AllowLocal: Boolean);
    procedure StopPoller;
    property OnLog: TRelayLogEvent read FOnLog write FOnLog;
  end;

  { Host Relay: captura quadros da tela e envia ao servidor como ponte }
  TDeskRelayHost = class(TThread)
  private
    FAPIURL: string;
    FToken: string;
    FSessionId: string;
    FAllowLocal: Boolean;
    FQuality: Integer;
    FRunning: Boolean;
    FOnLog: TRelayLogEvent;
    FSyncMsg: string;
    FInputThread: TDeskRelayHostInputThread;
    procedure Log(const S: string);
    procedure DoSyncLog;
    procedure ForwardLog(Sender: TObject; const Msg: string);
  protected
    procedure Execute; override;
  public
    constructor Create(const APIURL, Token, SessionId: string; AllowLocal: Boolean; AQuality: Integer = 48);
    destructor Destroy; override;
    procedure StopRelay;
    property OnLog: TRelayLogEvent read FOnLog write FOnLog;
  end;

  TDeskRelayClientInputThread = class(TThread)
  private
    FAPIURL, FToken, FSessionId: string;
    FAllowLocal, FRunning: Boolean;
    FOwner: TObject;
    FOnLog: TRelayLogEvent;
    FSyncMsg: string;
    procedure Log(const S: string);
    procedure DoSyncLog;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TObject; const APIURL, Token, SessionId: string; AllowLocal: Boolean);
    procedure StopSender;
    property OnLog: TRelayLogEvent read FOnLog write FOnLog;
  end;

  { Client Relay: consulta quadros na ponte do servidor e enfileira comandos do usuario }
  TDeskRelayClient = class(TThread)
  private
    FAPIURL: string;
    FToken: string;
    FSessionId: string;
    FAllowLocal: Boolean;
    FRunning: Boolean;
    FLatestFrameId: Cardinal;
    FSyncBmp: Graphics.TBitmap;
    FSyncFrameId: Cardinal;
    FInputQueue: TJSONArray;
    FLock: TRTLCriticalSection;
    FInputThread: TDeskRelayClientInputThread;
    FOnLog: TRelayLogEvent;
    FOnFrame: TRelayFrameEvent;
    FOnMonitorInfo: TRelayMonitorInfoEvent;
    FSyncMonitorCount: Integer;
    FSyncMonitorIndex: Integer;
    FSyncMsg: string;
    procedure Log(const S: string);
    procedure DoSyncLog;
    procedure DoSyncFrame;
    procedure ForwardLog(Sender: TObject; const Msg: string);
    function ExtractPendingInputs: TJSONArray;
  protected
    procedure Execute; override;
  public
    constructor Create(const APIURL, Token, SessionId: string; AllowLocal: Boolean);
    destructor Destroy; override;
    procedure StopRelay;
    procedure SendMouseMove(NormX, NormY: Word);
    procedure SendMouseButton(Button: Byte; IsDown: Boolean; NormX, NormY: Word);
    procedure SendMouseWheel(Delta: SmallInt);
    procedure SendKey(KeyCode: Word; IsDown: Boolean);
    procedure SendSelectMonitor(MonitorIndex: Integer);
    property OnLog: TRelayLogEvent read FOnLog write FOnLog;
    property OnFrame: TRelayFrameEvent read FOnFrame write FOnFrame;
    property OnMonitorInfo: TRelayMonitorInfoEvent read FOnMonitorInfo write FOnMonitorInfo;
  end;

implementation

function ComputeBitmapHash(Bmp: Graphics.TBitmap): QWord;
var
  P: PByte;
  Remaining: PtrUInt;
  Q: PQWord;
  Hash: QWord;
begin
  Result := 0;
  if (Bmp = nil) or (Bmp.RawImage.Data = nil) or (Bmp.RawImage.DataSize = 0) then Exit;
  Hash := QWord($CBF29CE484222325);
  Hash := (Hash xor QWord(Bmp.Width)) * QWord($100000001B3);
  Hash := (Hash xor QWord(Bmp.Height)) * QWord($100000001B3);
  P := Bmp.RawImage.Data;
  Remaining := Bmp.RawImage.DataSize;
  Q := PQWord(P);
  while Remaining >= 8 do begin
    Hash := (Hash xor Q^) * QWord($100000001B3);
    Inc(Q);
    Dec(Remaining, 8);
  end;
  P := PByte(Q);
  while Remaining > 0 do begin
    Hash := (Hash xor P^) * QWord($100000001B3);
    Inc(P);
    Dec(Remaining);
  end;
  Result := Hash;
end;

{ TDeskRelayHostInputThread }

constructor TDeskRelayHostInputThread.Create(const APIURL, Token, SessionId: string; AllowLocal: Boolean);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FAPIURL := APIURL;
  FToken := Token;
  FSessionId := SessionId;
  FAllowLocal := AllowLocal;
  FRunning := True;
end;

procedure TDeskRelayHostInputThread.StopPoller;
begin
  FRunning := False;
  Terminate;
end;

procedure TDeskRelayHostInputThread.Log(const S: string);
begin
  FSyncMsg := S;
  Synchronize(@DoSyncLog);
end;

procedure TDeskRelayHostInputThread.DoSyncLog;
begin
  if Assigned(FOnLog) then
    FOnLog(Self, FSyncMsg);
end;

procedure TDeskRelayHostInputThread.Execute;
var
  Client: TDeskKeepAliveHTTP;
  InputResp: TJSONObject;
  EventsArr: TJSONArray;
  I: Integer;
  EvObj: TJSONObject;
  EvType: string;
  X, Y, Btn, WheelDelta, KeyCode: Integer;
  IsDown: Boolean;
  LoggedError: Boolean;
begin
  Client := TDeskKeepAliveHTTP.Create(FAPIURL, FToken, FAllowLocal);
  LoggedError := False;
  try
    while FRunning and not Terminated do begin
      try
        InputResp := Client.GetRelayInput(FSessionId);
        if InputResp <> nil then begin
          try
            EventsArr := TJSONArray(InputResp.Find('events'));
            if EventsArr <> nil then begin
              for I := 0 to EventsArr.Count - 1 do begin
                EvObj := TJSONObject(EventsArr.Items[I]);
                if EvObj = nil then Continue;
                EvType := EvObj.Get('type', '');
                if EvType = 'move' then begin
                  X := EvObj.Get('x', 0);
                  Y := EvObj.Get('y', 0);
                  InjectMouseMove(Word(X), Word(Y));
                end else if EvType = 'button' then begin
                  Btn := EvObj.Get('btn', 1);
                  IsDown := EvObj.Get('down', True);
                  X := EvObj.Get('x', 0);
                  Y := EvObj.Get('y', 0);
                  InjectMouseButton(Byte(Btn), IsDown, Word(X), Word(Y));
                end else if EvType = 'wheel' then begin
                  WheelDelta := EvObj.Get('delta', 0);
                  InjectMouseWheel(SmallInt(WheelDelta));
                end else if EvType = 'key' then begin
                  KeyCode := EvObj.Get('key', 0);
                  IsDown := EvObj.Get('down', True);
                  InjectKeyEvent(Word(KeyCode), IsDown);
                end else if EvType = 'monitor' then begin
                  SetCaptureMonitorIndex(EvObj.Get('index', 0));
                end;
              end;
            end;
          finally
            InputResp.Free;
          end;
        end;
      except
        on E: Exception do begin
          if not LoggedError then begin
            LoggedError := True;
            Log('[PONTE HOST ERRO] Falha ao consultar comandos: ' + E.Message);
          end;
        end;
      end;
      Sleep(35);
    end;
  finally
    Client.Free;
  end;
end;

{ TDeskRelayHost }

constructor TDeskRelayHost.Create(const APIURL, Token, SessionId: string; AllowLocal: Boolean; AQuality: Integer);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FAPIURL := APIURL;
  FToken := Token;
  FSessionId := SessionId;
  FAllowLocal := AllowLocal;
  FQuality := AQuality;
  FRunning := True;
  FInputThread := TDeskRelayHostInputThread.Create(APIURL, Token, SessionId, AllowLocal);
  FInputThread.OnLog := @ForwardLog;
end;

destructor TDeskRelayHost.Destroy;
begin
  StopRelay;
  if FInputThread <> nil then begin
    FInputThread.WaitFor;
    FreeAndNil(FInputThread);
  end;
  inherited Destroy;
end;

procedure TDeskRelayHost.StopRelay;
begin
  FRunning := False;
  Terminate;
  if FInputThread <> nil then
    FInputThread.StopPoller;
end;

procedure TDeskRelayHost.ForwardLog(Sender: TObject; const Msg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, Msg);
end;

procedure TDeskRelayHost.Log(const S: string);
begin
  FSyncMsg := S;
  Synchronize(@DoSyncLog);
end;

procedure TDeskRelayHost.DoSyncLog;
begin
  if Assigned(FOnLog) then
    FOnLog(Self, FSyncMsg);
end;

procedure TDeskRelayHost.Execute;
var
  Client: TDeskKeepAliveHTTP;
  Bmp: Graphics.TBitmap;
  JpegStream: TMemoryStream;
  RawBytes, Base64Data: string;
  FrameId: Cardinal;
  FirstFrameConfirmed, SentFrame: Boolean;
  Resp: TJSONObject;
  CaptureFailures, LastMonitorIdx: Integer;
  CurHash, LastSentHash: QWord;
  LastSentTick, NowTick: QWord;
begin
  Log('[PONTE HOST] Iniciando transmissão em Modo Ponte (keep-alive) através do Servidor...');
  if FInputThread <> nil then
    FInputThread.Start;

  Client := TDeskKeepAliveHTTP.Create(FAPIURL, FToken, FAllowLocal);
  FrameId := 0;
  FirstFrameConfirmed := False;
  CaptureFailures := 0;
  LastSentHash := 0;
  LastSentTick := 0;
  LastMonitorIdx := -1;

  try
    while FRunning and not Terminated do begin
      SentFrame := False;
      try
        if CaptureScreenBitmap(Bmp) then begin
          CaptureFailures := 0;
          try
            CurHash := ComputeBitmapHash(Bmp);
            NowTick := GetTickCount64;
            if (FrameId = 0) or (CurHash <> LastSentHash) or
               (GetCaptureMonitorIndex <> LastMonitorIdx) or
               (NowTick - LastSentTick >= 3000) then begin
              JpegStream := TMemoryStream.Create;
              try
                CompressBitmapToJpegStream(Bmp, JpegStream, FQuality);
                Inc(FrameId);

                SetLength(RawBytes, JpegStream.Size);
                if JpegStream.Size > 0 then begin
                  Move(JpegStream.Memory^, RawBytes[1], JpegStream.Size);
                  RawBytes := InjectMonitorMetaIntoJpeg(RawBytes, GetCaptureMonitorCount, GetCaptureMonitorIndex);
                  Base64Data := EncodeStringBase64(RawBytes);

                  try
                    Resp := Client.PostRelayFrame(FSessionId, FrameId, Base64Data);
                    if Resp <> nil then begin
                      try
                        LastSentHash := CurHash;
                        LastSentTick := NowTick;
                        LastMonitorIdx := GetCaptureMonitorIndex;
                        SentFrame := True;
                        if not FirstFrameConfirmed then begin
                          Log('[PONTE HOST] Primeiro quadro enviado ao servidor (HTTP relay keep-alive).');
                          FirstFrameConfirmed := True;
                        end;
                      finally
                        Resp.Free;
                      end;
                    end else if FrameId = 1 then
                      Log('[PONTE HOST ERRO] Servidor nao confirmou o primeiro quadro.');
                  except
                    on E: Exception do begin
                      if (FrameId <= 3) or (FrameId mod 30 = 0) then
                        Log('[PONTE HOST ERRO] Falha ao enviar quadro ' + IntToStr(FrameId) + ': ' + E.Message);
                    end;
                  end;
                end;
              finally
                JpegStream.Free;
              end;
            end;
          finally
            Bmp.Free;
          end;
        end else begin
          Inc(CaptureFailures);
          if (CaptureFailures = 1) or (CaptureFailures mod 30 = 0) then
            Log('[PONTE HOST ERRO] Falha ao capturar tela. Verifique se ha uma area de trabalho interativa desbloqueada.');
        end;
      except
        on E: Exception do
          Log('[PONTE HOST ERRO] Falha na captura ou compactacao: ' + E.Message);
      end;

      if SentFrame then Sleep(25) else Sleep(35);
    end;
  finally
    Client.Free;
    Log('[PONTE HOST] Transmissão em Modo Ponte finalizada.');
  end;
end;

{ TDeskRelayClientInputThread }

constructor TDeskRelayClientInputThread.Create(AOwner: TObject; const APIURL, Token, SessionId: string; AllowLocal: Boolean);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FOwner := AOwner;
  FAPIURL := APIURL;
  FToken := Token;
  FSessionId := SessionId;
  FAllowLocal := AllowLocal;
  FRunning := True;
end;

procedure TDeskRelayClientInputThread.StopSender;
begin
  FRunning := False;
  Terminate;
end;

procedure TDeskRelayClientInputThread.Log(const S: string);
begin
  FSyncMsg := S;
  Synchronize(@DoSyncLog);
end;

procedure TDeskRelayClientInputThread.DoSyncLog;
begin
  if Assigned(FOnLog) then
    FOnLog(Self, FSyncMsg);
end;

procedure TDeskRelayClientInputThread.Execute;
var
  Client: TDeskKeepAliveHTTP;
  PendingInputs: TJSONArray;
  PostResp: TJSONObject;
  OwnerClient: TDeskRelayClient;
begin
  OwnerClient := TDeskRelayClient(FOwner);
  Client := TDeskKeepAliveHTTP.Create(FAPIURL, FToken, FAllowLocal);
  try
    while FRunning and not Terminated do begin
      try
        PendingInputs := OwnerClient.ExtractPendingInputs;
        if PendingInputs <> nil then begin
          try
            if PendingInputs.Count > 0 then begin
              PostResp := Client.PostRelayInput(FSessionId, PendingInputs);
              if PostResp <> nil then PostResp.Free;
            end;
          finally
            PendingInputs.Free;
          end;
        end;
      except
        on E: Exception do
          Log('[PONTE CLIENTE ERRO] Falha ao enviar comando: ' + E.Message);
      end;
      Sleep(25);
    end;
  finally
    Client.Free;
  end;
end;

{ TDeskRelayClient }

constructor TDeskRelayClient.Create(const APIURL, Token, SessionId: string; AllowLocal: Boolean);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FAPIURL := APIURL;
  FToken := Token;
  FSessionId := SessionId;
  FAllowLocal := AllowLocal;
  FRunning := True;
  FLatestFrameId := 0;
  FSyncBmp := Graphics.TBitmap.Create;
  FInputQueue := TJSONArray.Create;
  InitCriticalSection(FLock);
  FInputThread := TDeskRelayClientInputThread.Create(Self, APIURL, Token, SessionId, AllowLocal);
  FInputThread.OnLog := @ForwardLog;
end;

destructor TDeskRelayClient.Destroy;
begin
  StopRelay;
  if FInputThread <> nil then begin
    FInputThread.WaitFor;
    FreeAndNil(FInputThread);
  end;
  DoneCriticalSection(FLock);
  FSyncBmp.Free;
  FInputQueue.Free;
  inherited Destroy;
end;

procedure TDeskRelayClient.StopRelay;
begin
  FRunning := False;
  Terminate;
  if FInputThread <> nil then
    FInputThread.StopSender;
end;

procedure TDeskRelayClient.ForwardLog(Sender: TObject; const Msg: string);
begin
  if Assigned(FOnLog) then
    FOnLog(Self, Msg);
end;

procedure TDeskRelayClient.Log(const S: string);
begin
  FSyncMsg := S;
  Synchronize(@DoSyncLog);
end;

procedure TDeskRelayClient.DoSyncLog;
begin
  if Assigned(FOnLog) then
    FOnLog(Self, FSyncMsg);
end;

procedure TDeskRelayClient.DoSyncFrame;
begin
  if Assigned(FOnMonitorInfo) and (FSyncMonitorCount > 0) then
    FOnMonitorInfo(Self, FSyncMonitorCount, FSyncMonitorIndex);
  if Assigned(FOnFrame) then
    FOnFrame(Self, FSyncBmp, FSyncFrameId);
end;

function TDeskRelayClient.ExtractPendingInputs: TJSONArray;
begin
  EnterCriticalSection(FLock);
  try
    if FInputQueue.Count = 0 then Exit(nil);
    Result := FInputQueue;
    FInputQueue := TJSONArray.Create;
  finally
    LeaveCriticalSection(FLock);
  end;
end;

procedure TDeskRelayClient.SendMouseMove(NormX, NormY: Word);
var
  Obj, LastObj: TJSONObject;
begin
  EnterCriticalSection(FLock);
  try
    if FInputQueue.Count > 0 then begin
      LastObj := TJSONObject(FInputQueue.Items[FInputQueue.Count - 1]);
      if (LastObj <> nil) and (LastObj.Get('type', '') = 'move') then begin
        LastObj.Integers['x'] := NormX;
        LastObj.Integers['y'] := NormY;
        Exit;
      end;
    end;
    Obj := TJSONObject.Create(['type', 'move', 'x', NormX, 'y', NormY]);
    FInputQueue.Add(Obj);
  finally
    LeaveCriticalSection(FLock);
  end;
end;

procedure TDeskRelayClient.SendMouseButton(Button: Byte; IsDown: Boolean; NormX, NormY: Word);
var
  Obj: TJSONObject;
begin
  Obj := TJSONObject.Create(['type', 'button', 'btn', Button, 'down', IsDown, 'x', NormX, 'y', NormY]);
  EnterCriticalSection(FLock);
  try
    FInputQueue.Add(Obj);
  finally
    LeaveCriticalSection(FLock);
  end;
end;

procedure TDeskRelayClient.SendMouseWheel(Delta: SmallInt);
var
  Obj: TJSONObject;
begin
  Obj := TJSONObject.Create(['type', 'wheel', 'delta', Delta]);
  EnterCriticalSection(FLock);
  try
    FInputQueue.Add(Obj);
  finally
    LeaveCriticalSection(FLock);
  end;
end;

procedure TDeskRelayClient.SendKey(KeyCode: Word; IsDown: Boolean);
var
  Obj: TJSONObject;
begin
  Obj := TJSONObject.Create(['type', 'key', 'key', KeyCode, 'down', IsDown]);
  EnterCriticalSection(FLock);
  try
    FInputQueue.Add(Obj);
  finally
    LeaveCriticalSection(FLock);
  end;
end;

procedure TDeskRelayClient.SendSelectMonitor(MonitorIndex: Integer);
var
  Obj: TJSONObject;
begin
  Obj := TJSONObject.Create(['type', 'monitor', 'index', MonitorIndex]);
  EnterCriticalSection(FLock);
  try
    FInputQueue.Add(Obj);
  finally
    LeaveCriticalSection(FLock);
  end;
end;

procedure TDeskRelayClient.Execute;
var
  Client: TDeskKeepAliveHTTP;
  Resp: TJSONObject;
  FrameId: Cardinal;
  Base64Data, RawBytes, StatusStr: string;
  JpegStream: TMemoryStream;
  Jpg: TJPEGImage;
  FirstFrameReceived, GotNewFrame: Boolean;
  LastProgressLog, LastFrameTime: QWord;
begin
  Log('[PONTE CLIENTE] Conectando à ponte do servidor (keep-alive)...');
  if FInputThread <> nil then
    FInputThread.Start;

  Client := TDeskKeepAliveHTTP.Create(FAPIURL, FToken, FAllowLocal);
  FirstFrameReceived := False;
  LastProgressLog := 0;
  LastFrameTime := GetTickCount64;

  try
    while FRunning and not Terminated do begin
      GotNewFrame := False;
      try
        Resp := Client.GetRelayFrame(FSessionId, FLatestFrameId);
        if Resp <> nil then begin
          try
            StatusStr := Resp.Get('status', '');
            FrameId := Cardinal(Resp.Get('frame_id', 0));
            Base64Data := Resp.Get('frame_data', '');

            if (StatusStr <> 'unchanged') and (FrameId > FLatestFrameId) and (Base64Data <> '') then begin
              RawBytes := DecodeStringBase64(Base64Data);

              if Length(RawBytes) > 0 then begin
                ExtractMonitorMetaFromJpeg(RawBytes, FSyncMonitorCount, FSyncMonitorIndex);
                JpegStream := TMemoryStream.Create;
                Jpg := TJPEGImage.Create;
                try
                  JpegStream.WriteBuffer(RawBytes[1], Length(RawBytes));
                  JpegStream.Position := 0;
                  Jpg.LoadFromStream(JpegStream);
                  FSyncBmp.Assign(Jpg);
                  FSyncFrameId := FrameId;
                  Synchronize(@DoSyncFrame);
                  FLatestFrameId := FrameId;
                  LastFrameTime := GetTickCount64;
                  GotNewFrame := True;
                  if not FirstFrameReceived then begin
                    Log('[PONTE CLIENTE] Primeiro JPEG recebido e decodificado. Quadro=' + IntToStr(FrameId));
                    FirstFrameReceived := True;
                  end;
                finally
                  Jpg.Free;
                  JpegStream.Free;
                end;
              end;
            end;
          finally
            Resp.Free;
          end;
        end;
      except
        on E: Exception do
          Log('[PONTE CLIENTE ERRO] ' + E.Message);
      end;

      if (GetTickCount64 - LastFrameTime >= 10000) and
         ((LastProgressLog = 0) or (GetTickCount64 - LastProgressLog >= 15000)) then begin
        LastProgressLog := GetTickCount64;
        Log('[PONTE CLIENTE ESPERA] Sem imagem nova ha ' + IntToStr((GetTickCount64 - LastFrameTime) div 1000) +
          's. Confira [PHP COMUNICACAO] e o log [PONTE HOST] no computador remoto.');
      end;

      if GotNewFrame then Sleep(10) else Sleep(35);
    end;
  finally
    Client.Free;
    Log('[PONTE CLIENTE] Conexão com a ponte do servidor encerrada.');
  end;
end;

end.
