unit Unit1;

interface

uses
  Winapi.Windows,
  Winapi.WinSock,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Vcl.Forms,
  Vcl.Controls,
  Vcl.StdCtrls,
  IdBaseComponent,
  IdComponent,
  IdCustomTCPServer,
  IdTCPServer,
  IdTCPConnection,
  IdSocketHandle,
  IdFTPServer,
  IdContext,
  IdGlobal,
  IdThreadComponent,
  IdFTPList,
  IdFTPListOutput,
  IdCmdTCPServer,
  IdExplicitTLSClientServerBase,
  IdIOHandler,
  IdIOHandlerSocket;

type
  TForm1 = class(TForm)
    IdFTPServer1: TIdFTPServer;
    IdThreadComponent1: TIdThreadComponent;
    StartButton: TButton;
    StopButton: TButton;
    LogMemo: TMemo;

    procedure FormCreate(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);

    procedure StartButtonClick(Sender: TObject);
    procedure StopButtonClick(Sender: TObject);

    procedure IdFTPServer1Connect(AContext: TIdContext);
    procedure IdFTPServer1Disconnect(AContext: TIdContext);

    procedure IdFTPServer1UserLogin(ASender: TIdFTPServerContext;
      const AUsername, APassword: string; var VAuthenticated: Boolean);

    procedure IdFTPServer1ChangeDirectory(ASender: TIdFTPServerContext;
      var VDirectory: TIdFTPFileName);

    procedure IdFTPServer1ListDirectory(ASender: TIdFTPServerContext;
      const APath: TIdFTPFileName; ADirectoryListing: TIdFTPListOutput;
      const ACmd, ASwitches: string);

    procedure IdFTPServer1MakeDirectory(ASender: TIdFTPServerContext;
      var VDirectory: TIdFTPFileName);

    procedure IdFTPServer1RemoveDirectory(ASender: TIdFTPServerContext;
      var VDirectory: TIdFTPFileName);

    procedure IdFTPServer1DeleteFile(ASender: TIdFTPServerContext;
      const AFileName: TIdFTPFileName);

    procedure IdFTPServer1RetrieveFile(ASender: TIdFTPServerContext;
      const AFileName: TIdFTPFileName; var VStream: TStream);

    procedure IdFTPServer1StoreFile(ASender: TIdFTPServerContext;
      const AFileName: TIdFTPFileName; const AAppend: Boolean; var VStream: TStream);

  private
    FRootDirAbs: string;
    FStopping: Boolean;

    procedure Log(const Msg: string);

    function NormalizeRootDir(const Candidate: string): string;
    procedure EnsureRootDir;

    function CleanFtpPath(const S: string): string;
    function ResolveVirtualPath(const CurrentDir, Given: string): string;
    function MapVirtualToPhysical(const VirtAbs: string): string;

    procedure TuneDataChannel(const Ctx: TIdFTPServerContext);

    function OpenReadSequential(const FileName: string): TStream;
    procedure RejectIfStopping;
  public
  end;

var
  Form1: TForm1;

implementation

{$R *.dfm}

////////////////////////////////////////////////////////////////////////////////
// Thread-safe logging
////////////////////////////////////////////////////////////////////////////////

procedure TForm1.Log(const Msg: string);
var
  S: string;
begin
  S := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now) + ' - ' + Msg;

  if (csDestroying in ComponentState) or (LogMemo = nil) then
    Exit;

  if TThread.Current.ThreadID = MainThreadID then
    LogMemo.Lines.Add(S)
  else
    TThread.Queue(nil,
      procedure
      begin
        if (csDestroying in ComponentState) or (LogMemo = nil) then Exit;
        LogMemo.Lines.Add(S);
      end);
end;

procedure TForm1.RejectIfStopping;
begin
  if FStopping then
    raise Exception.Create('Server is shutting down');
end;

////////////////////////////////////////////////////////////////////////////////
// Root + path mapping
////////////////////////////////////////////////////////////////////////////////

function TForm1.NormalizeRootDir(const Candidate: string): string;
var
  Root, Base: string;
begin
  Root := Candidate;
  if Root.Trim = '' then
    Root := ExtractFilePath(Application.ExeName);
  if Root.Trim = '' then
    Root := TPath.GetDocumentsPath;

  Base := TPath.Combine(Root, 'ftproot');

  try
    Result := TPath.GetFullPath(Base);
  except
    Result := TPath.GetFullPath(TPath.Combine(TPath.GetDocumentsPath, 'ftproot'));
  end;

  if not TDirectory.Exists(Result) then
    TDirectory.CreateDirectory(Result);
end;

procedure TForm1.EnsureRootDir;
begin
  if FRootDirAbs = '' then
  begin
    FRootDirAbs := NormalizeRootDir(ExtractFilePath(ParamStr(0)));
    Log('FTP root: ' + FRootDirAbs);
  end;
end;

function TForm1.CleanFtpPath(const S: string): string;
var
  X: string;
begin
  X := S.Trim;

  if (Length(X) >= 2) and (X[1] = '"') and (X[Length(X)] = '"') then
    X := X.Substring(1, Length(X) - 2);

  X := StringReplace(X, '\', '/', [rfReplaceAll]);
  X := StringReplace(X, '/./', '/', [rfReplaceAll]);

  while Pos('//', X) > 0 do
    X := StringReplace(X, '//', '/', [rfReplaceAll]);

  if (X = '') or (X = '.') or (X = '/') then
    Exit('/');

  if (Length(X) > 1) and X.EndsWith('/') then
    Delete(X, Length(X), 1);

  Result := X;
end;

function TForm1.ResolveVirtualPath(const CurrentDir, Given: string): string;
var
  G, Base: string;
begin
  G := CleanFtpPath(Given);

  if G.StartsWith('/') then
    Exit(G);

  Base := CleanFtpPath(CurrentDir);
  if Base = '/' then
    Exit('/' + G);

  Result := Base + '/' + G;
  Result := CleanFtpPath(Result);
end;

function TForm1.MapVirtualToPhysical(const VirtAbs: string): string;
var
  Rel, Full: string;
begin
  EnsureRootDir;

  if (VirtAbs = '') or (VirtAbs = '/') then
    Exit(FRootDirAbs);

  Rel := VirtAbs;
  if Rel.StartsWith('/') then
    Rel := Rel.Substring(1);

  Rel := StringReplace(Rel, '..', '', [rfReplaceAll]);

  try
    Full := TPath.GetFullPath(TPath.Combine(FRootDirAbs, Rel));
    if not Full.StartsWith(FRootDirAbs, True) then
      Exit(FRootDirAbs);
    Result := Full;
  except
    Result := FRootDirAbs;
  end;
end;

////////////////////////////////////////////////////////////////////////////////
// Data-channel tuning (robust)
////////////////////////////////////////////////////////////////////////////////

procedure TForm1.TuneDataChannel(const Ctx: TIdFTPServerContext);
var
  BufSize: Integer;

  procedure TuneBinding(B: TIdSocketHandle);
  begin
    if not Assigned(B) then Exit;
    B.SetSockOpt(IPPROTO_TCP, TCP_NODELAY, 1);
    B.SetSockOpt(SOL_SOCKET, SO_SNDBUF, BufSize);
    B.SetSockOpt(SOL_SOCKET, SO_RCVBUF, BufSize);
  end;

var
  DCObj: TObject;
  DCConn: TIdTCPConnection;
  DCIO  : TIdIOHandlerSocket;
begin
  BufSize := 4 * 1024 * 1024;

  TuneBinding(Ctx.Binding);

  DCObj := TObject(Ctx.DataChannel);
  if not Assigned(DCObj) then Exit;

  if DCObj is TIdTCPConnection then
  begin
    DCConn := TIdTCPConnection(DCObj);
    TuneBinding(DCConn.Socket.Binding);
    Exit;
  end;

  if DCObj is TIdIOHandlerSocket then
  begin
    DCIO := TIdIOHandlerSocket(DCObj);
    TuneBinding(DCIO.Binding);
    DCIO.SendBufferSize := BufSize;
    DCIO.RecvBufferSize := BufSize;
    Exit;
  end;
end;

////////////////////////////////////////////////////////////////////////////////
// Sequential read (Windows read-ahead)
////////////////////////////////////////////////////////////////////////////////

function TForm1.OpenReadSequential(const FileName: string): TStream;
var
  H: THandle;
begin
  H := CreateFile(PChar(FileName),
                  GENERIC_READ,
                  FILE_SHARE_READ or FILE_SHARE_WRITE or FILE_SHARE_DELETE,
                  nil,
                  OPEN_EXISTING,
                  FILE_ATTRIBUTE_NORMAL or FILE_FLAG_SEQUENTIAL_SCAN,
                  0);
  if H = INVALID_HANDLE_VALUE then
    raise Exception.CreateFmt('Cannot open file: %s (WinErr=%d)', [FileName, GetLastError]);

  Result := THandleStream.Create(H);
end;

////////////////////////////////////////////////////////////////////////////////
// Form lifecycle
////////////////////////////////////////////////////////////////////////////////

procedure TForm1.FormCreate(Sender: TObject);
begin
  FStopping := False;
  EnsureRootDir;
  IdFTPServer1.DefaultPort := 2121;
end;

procedure TForm1.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  if IdFTPServer1.Active then
    StopButtonClick(nil);
end;

////////////////////////////////////////////////////////////////////////////////
// Start/Stop
////////////////////////////////////////////////////////////////////////////////

procedure TForm1.StartButtonClick(Sender: TObject);
begin
  EnsureRootDir;

  if not IdFTPServer1.Active then
  begin
    FStopping := False;
    IdFTPServer1.Active := True;
    Log('FTP server started on port ' + IdFTPServer1.DefaultPort.ToString);
  end;
end;

procedure TForm1.StopButtonClick(Sender: TObject);
var
  L: TList;
  Arr: array of TIdContext;
  I: Integer;
  T0: Cardinal;
begin
  if not IdFTPServer1.Active then Exit;

  StopButton.Enabled := False;
  StartButton.Enabled := False;
  try
    Log('Stop requested: closing all connections...');

    // 0) From now on, do not allow any new commands/connections
    FStopping := True;

    // 1) Safely copy contexts (LOCK only for copying!)
    L := IdFTPServer1.Contexts.LockList;
    try
      SetLength(Arr, L.Count);
      for I := 0 to L.Count - 1 do
        Arr[I] := TIdContext(L[I]);
    finally
      IdFTPServer1.Contexts.UnlockList;
    end;

    // 2) Actively close all connections (WITHOUT Active := False)
    for I := 0 to High(Arr) do
    begin
      try
        if Assigned(Arr[I]) and Assigned(Arr[I].Connection) then
          Arr[I].Connection.Disconnect;
      except
      end;
    end;

    // 3) Briefly wait until threads/contexts are really gone (max 5s)
    T0 := GetTickCount;
    while (IdFTPServer1.Contexts.Count > 0) and (GetTickCount - T0 < 5000) do
    begin
      Application.ProcessMessages;
      Sleep(20);
    end;

    // 4) Now stop the listener
    IdFTPServer1.Active := False;

    Log('FTP server stopped (Contexts=' + IdFTPServer1.Contexts.Count.ToString + ')');
  finally
    StartButton.Enabled := True;
    StopButton.Enabled := True;
  end;
end;


////////////////////////////////////////////////////////////////////////////////
// Indy events
////////////////////////////////////////////////////////////////////////////////

procedure TForm1.IdFTPServer1Connect(AContext: TIdContext);
begin
  EnsureRootDir;

  if FStopping then
  begin
    try
      AContext.Connection.Disconnect;
    except
    end;
    Exit;
  end;

  Log('Connected: ' + AContext.Binding.PeerIP);
end;


procedure TForm1.IdFTPServer1Disconnect(AContext: TIdContext);
begin
  Log('Disconnected: ' + AContext.Binding.PeerIP);
end;

procedure TForm1.IdFTPServer1UserLogin(ASender: TIdFTPServerContext;
  const AUsername, APassword: string; var VAuthenticated: Boolean);
begin
  EnsureRootDir;

  VAuthenticated := SameText(AUsername, 'testuser') and (APassword = 'secret');
  if VAuthenticated then
  begin
    ASender.HomeDir := '/';
    ASender.CurrentDir := '/';
    Log(Format('User logged in: %s from %s', [AUsername, ASender.Binding.PeerIP]));
  end
  else
    Log(Format('Failed login: %s from %s', [AUsername, ASender.Binding.PeerIP]));
end;

procedure TForm1.IdFTPServer1ChangeDirectory(ASender: TIdFTPServerContext;
  var VDirectory: TIdFTPFileName);
var
  Raw, TargetVirt, TargetPhys: string;
begin
  EnsureRootDir;
  RejectIfStopping;

  Raw := CleanFtpPath(string(VDirectory));
  TargetVirt := ResolveVirtualPath(ASender.CurrentDir, Raw);
  TargetPhys := MapVirtualToPhysical(TargetVirt);

  if TargetVirt = '/' then
  begin
    ASender.CurrentDir := '/';
    VDirectory := '/';
    Log('CWD: / -> ' + TargetPhys);
    Exit;
  end;

  if not TDirectory.Exists(TargetPhys) then
    raise Exception.Create('Directory not found');

  ASender.CurrentDir := TargetVirt;
  VDirectory := TIdFTPFileName(TargetVirt);
end;

procedure TForm1.IdFTPServer1ListDirectory(ASender: TIdFTPServerContext;
  const APath: TIdFTPFileName; ADirectoryListing: TIdFTPListOutput;
  const ACmd, ASwitches: string);
var
  PathParam, Virt, PhysDir, ItemPath: string;
  SR: TSearchRec;
  Item: TIdFTPListItem;
begin
  EnsureRootDir;
  RejectIfStopping;

  PathParam := string(APath);

  if PathParam.Trim = '' then
    Virt := CleanFtpPath(ASender.CurrentDir)
  else
    Virt := ResolveVirtualPath(ASender.CurrentDir, PathParam);

  PhysDir := MapVirtualToPhysical(Virt);

  if not TDirectory.Exists(PhysDir) then
    Exit;

  if FindFirst(TPath.Combine(PhysDir, '*'), faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Name = '.') or (SR.Name = '..') then Continue;

      ItemPath := TPath.Combine(PhysDir, SR.Name);

      Item := ADirectoryListing.Add;
      Item.FileName := SR.Name;

      if (SR.Attr and faDirectory) <> 0 then
      begin
        Item.ItemType := ditDirectory;
        Item.Size := 0;
      end
      else
      begin
        Item.ItemType := ditFile;
        Item.Size := SR.Size;
      end;

      Item.ModifiedDate := TFile.GetLastWriteTime(ItemPath);
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
end;

procedure TForm1.IdFTPServer1MakeDirectory(ASender: TIdFTPServerContext;
  var VDirectory: TIdFTPFileName);
var
  Virt, PhysPath: string;
begin
  EnsureRootDir;
  RejectIfStopping;

  Virt := ResolveVirtualPath(ASender.CurrentDir, string(VDirectory));
  PhysPath := MapVirtualToPhysical(Virt);

  if not TDirectory.Exists(PhysPath) then
    TDirectory.CreateDirectory(PhysPath);

  VDirectory := TIdFTPFileName(Virt);
end;

procedure TForm1.IdFTPServer1RemoveDirectory(ASender: TIdFTPServerContext;
  var VDirectory: TIdFTPFileName);
var
  Virt, PhysPath: string;
begin
  EnsureRootDir;
  RejectIfStopping;

  Virt := ResolveVirtualPath(ASender.CurrentDir, string(VDirectory));
  PhysPath := MapVirtualToPhysical(Virt);

  if SameText(PhysPath, FRootDirAbs) then
    raise Exception.Create('Root cannot be deleted');

  if TDirectory.Exists(PhysPath) then
    TDirectory.Delete(PhysPath, True);

  VDirectory := TIdFTPFileName(Virt);
end;

procedure TForm1.IdFTPServer1DeleteFile(ASender: TIdFTPServerContext;
  const AFileName: TIdFTPFileName);
var
  Virt, PhysPath: string;
begin
  EnsureRootDir;
  RejectIfStopping;

  Virt := ResolveVirtualPath(ASender.CurrentDir, string(AFileName));
  PhysPath := MapVirtualToPhysical(Virt);

  if not TFile.Exists(PhysPath) then
    raise Exception.Create('File not found');

  TFile.Delete(PhysPath);
end;

procedure TForm1.IdFTPServer1RetrieveFile(ASender: TIdFTPServerContext;
  const AFileName: TIdFTPFileName; var VStream: TStream);
var
  Virt, PhysPath: string;
begin
  EnsureRootDir;
  RejectIfStopping;

  TuneDataChannel(ASender);

  Virt := ResolveVirtualPath(ASender.CurrentDir, string(AFileName));
  PhysPath := MapVirtualToPhysical(Virt);

  if not TFile.Exists(PhysPath) then
    raise Exception.Create('File not found');

  VStream := OpenReadSequential(PhysPath);
end;

procedure TForm1.IdFTPServer1StoreFile(ASender: TIdFTPServerContext;
  const AFileName: TIdFTPFileName; const AAppend: Boolean; var VStream: TStream);
var
  Virt, PhysPath, Dir: string;
  Mode: Word;
begin
  EnsureRootDir;
  RejectIfStopping;

  TuneDataChannel(ASender);

  Virt := ResolveVirtualPath(ASender.CurrentDir, string(AFileName));
  PhysPath := MapVirtualToPhysical(Virt);

  Dir := TPath.GetDirectoryName(PhysPath);
  if (Dir <> '') and (not TDirectory.Exists(Dir)) then
    TDirectory.CreateDirectory(Dir);

  if AAppend and TFile.Exists(PhysPath) then
    Mode := fmOpenReadWrite
  else
    Mode := fmCreate;

  VStream := TFileStream.Create(PhysPath, Mode);
  if AAppend then
    VStream.Position := VStream.Size;
end;

end.
