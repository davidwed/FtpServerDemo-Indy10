object Form1: TForm1
  Left = 0
  Top = 0
  Caption = 'Indy FTP Server'
  ClientHeight = 520
  ClientWidth = 860
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  DesignSize = (
    860
    520)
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
  end
  object IdFTPServer1: TIdFTPServer
    Bindings = <>
    DefaultPort = 2121
    OnConnect = IdFTPServer1Connect
    OnDisconnect = IdFTPServer1Disconnect
    CommandHandlers = <>
    ExceptionReply.Code = '500'
    ExceptionReply.Text.Strings = (
      'Unknown Internal Error')
    Greeting.Code = '220'
    Greeting.Text.Strings = (
      'Indy FTP Server ready.')
    HelpReply.Code = ''
    MaxConnectionReply.Code = '300'
    MaxConnectionReply.Text.Strings = (
      'Too many connections. Try again later.')
    ReplyTexts = <>
    ReplyUnknownCommand.Code = '500'
    ReplyUnknownCommand.Text.Strings = (
      'Unknown Command')
    DirSeparator = '/'
    AnonymousAccounts.Strings = (
      'anonymous'
      'ftp'
      'guest')
    ServerInfo.CaseSensitive = True
    OnChangeDirectory = IdFTPServer1ChangeDirectory
    OnUserLogin = IdFTPServer1UserLogin
    OnListDirectory = IdFTPServer1ListDirectory
    OnDeleteFile = IdFTPServer1DeleteFile
    OnRetrieveFile = IdFTPServer1RetrieveFile
    OnStoreFile = IdFTPServer1StoreFile
    OnMakeDirectory = IdFTPServer1MakeDirectory
    OnRemoveDirectory = IdFTPServer1RemoveDirectory
    SITECommands = <>
    MLSDFacts = []
    ReplyUnknownSITCommand.Code = '500'
    ReplyUnknownSITCommand.Text.Strings = (
      'Invalid SITE command.')
    Left = 744
    Top = 16
  end
  object IdThreadComponent1: TIdThreadComponent
    Active = False
    Loop = False
    Priority = tpNormal
    StopMode = smTerminate
    Left = 744
    Top = 72
  end
end
