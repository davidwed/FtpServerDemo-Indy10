object Form1: TForm1
  Left = 0
  Top = 0
  Caption = 'Indy FTP Server'
  ClientHeight = 520
  ClientWidth = 860
  Position = poScreenCenter
  OnCreate = FormCreate
  OnClose = FormClose
  PixelsPerInch = 96
  TextHeight = 15

  object StartButton: TButton
    Left = 16
    Top = 16
    Width = 120
    Height = 33
    Caption = 'Start'
    TabOrder = 0
    OnClick = StartButtonClick
  end

  object StopButton: TButton
    Left = 152
    Top = 16
    Width = 120
    Height = 33
    Caption = 'Stop'
    TabOrder = 1
    OnClick = StopButtonClick
  end

  object LogMemo: TMemo
    Left = 16
    Top = 64
    Width = 828
    Height = 440
    Anchors = [akLeft, akTop, akRight, akBottom]
    ScrollBars = ssVertical
    TabOrder = 2
    WantReturns = True
    WantTabs = False
  end

  object IdFTPServer1: TIdFTPServer
    Bindings = <>
    DefaultPort = 2121
    ListenQueue = 15
    MaxConnections = 0
    OnConnect = IdFTPServer1Connect
    OnDisconnect = IdFTPServer1Disconnect
    OnUserLogin = IdFTPServer1UserLogin
    OnChangeDirectory = IdFTPServer1ChangeDirectory
    OnListDirectory = IdFTPServer1ListDirectory
    OnMakeDirectory = IdFTPServer1MakeDirectory
    OnRemoveDirectory = IdFTPServer1RemoveDirectory
    OnDeleteFile = IdFTPServer1DeleteFile
    OnRetrieveFile = IdFTPServer1RetrieveFile
    OnStoreFile = IdFTPServer1StoreFile
    Left = 744
    Top = 16
  end

  object IdThreadComponent1: TIdThreadComponent
    Left = 744
    Top = 72
  end
end
