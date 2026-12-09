object frmMain: TfrmMain
  Left = 0
  Top = 0
  Caption = 'PoseCam5 - OpenCV5 DNN CPU '#54252#51592' '#52769#51221' (MoveNet)'
  ClientHeight = 780
  ClientWidth = 1340
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poScreenCenter
  OnClose = FormClose
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  TextHeight = 15
  object pnlTop: TPanel
    Left = 0
    Top = 0
    Width = 1340
    Height = 102
    Align = alTop
    BevelOuter = bvNone
    TabOrder = 0
    object lblSource: TLabel
      Left = 12
      Top = 8
      Width = 24
      Height = 15
      Caption = #51077#47141
    end
    object lblCamera: TLabel
      Left = 134
      Top = 8
      Width = 90
      Height = 15
      Caption = #52852#47700#46972' ('#44032#49345' '#51228#50808')'
    end
    object lblVideo: TLabel
      Left = 520
      Top = 8
      Width = 60
      Height = 15
      Caption = #48708#46356#50724' '#54028#51068
    end
    object lblRes: TLabel
      Left = 12
      Top = 54
      Width = 36
      Height = 15
      Caption = #54644#49345#46020
    end
    object lblRot: TLabel
      Left = 134
      Top = 54
      Width = 24
      Height = 15
      Caption = #54924#51204
    end
    object lblModel: TLabel
      Left = 262
      Top = 54
      Width = 24
      Height = 15
      Caption = #47784#45944
    end
    object lblSide: TLabel
      Left = 468
      Top = 54
      Width = 60
      Height = 15
      Caption = #44536#47532#45716' '#47732
    end
    object cbSource: TComboBox
      Left = 12
      Top = 26
      Width = 112
      Height = 23
      Style = csDropDownList
      TabOrder = 0
      OnChange = cbSourceChange
    end
    object cbCamera: TComboBox
      Left = 134
      Top = 26
      Width = 300
      Height = 23
      Style = csDropDownList
      TabOrder = 1
    end
    object btnRefresh: TButton
      Left = 440
      Top = 25
      Width = 66
      Height = 25
      Caption = #49352#47196#44256#52840
      TabOrder = 2
      OnClick = btnRefreshClick
    end
    object edtVideo: TEdit
      Left = 520
      Top = 26
      Width = 430
      Height = 23
      ReadOnly = True
      TabOrder = 3
    end
    object btnBrowse: TButton
      Left = 956
      Top = 25
      Width = 80
      Height = 25
      Caption = #54028#51068' '#50676#44592'...'
      TabOrder = 4
      OnClick = btnBrowseClick
    end
    object cbRes: TComboBox
      Left = 12
      Top = 72
      Width = 112
      Height = 23
      Style = csDropDownList
      TabOrder = 5
    end
    object cbRot: TComboBox
      Left = 134
      Top = 72
      Width = 120
      Height = 23
      Style = csDropDownList
      TabOrder = 6
      OnChange = cbRotChange
    end
    object cbModel: TComboBox
      Left = 262
      Top = 72
      Width = 196
      Height = 23
      Style = csDropDownList
      TabOrder = 7
    end
    object cbSide: TComboBox
      Left = 468
      Top = 72
      Width = 110
      Height = 23
      Style = csDropDownList
      TabOrder = 8
      OnChange = cbSideChange
    end
    object chkPace: TCheckBox
      Left = 596
      Top = 74
      Width = 150
      Height = 19
      Caption = #50896#47000' '#49549#46020#47196' '#51116#49373
      Checked = True
      State = cbChecked
      TabOrder = 9
      OnClick = chkPaceClick
    end
    object chkLoop: TCheckBox
      Left = 752
      Top = 74
      Width = 90
      Height = 19
      Caption = #48152#48373' '#51116#49373
      Checked = True
      State = cbChecked
      TabOrder = 10
      OnClick = chkPaceClick
    end
    object btnStart: TButton
      Left = 1060
      Top = 56
      Width = 120
      Height = 38
      Caption = #49884#51089
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -15
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 11
      OnClick = btnStartClick
    end
    object btnStop: TButton
      Left = 1190
      Top = 56
      Width = 120
      Height = 38
      Caption = #51221#51648
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -15
      Font.Name = 'Segoe UI'
      Font.Style = [fsBold]
      ParentFont = False
      TabOrder = 12
      OnClick = btnStopClick
    end
  end
  object pnlRight: TPanel
    Left = 870
    Top = 102
    Width = 470
    Height = 659
    Align = alRight
    BevelOuter = bvNone
    TabOrder = 1
    object memLog: TMemo
      Left = 0
      Top = 0
      Width = 470
      Height = 659
      Align = alClient
      Font.Charset = DEFAULT_CHARSET
      Font.Color = clWindowText
      Font.Height = -13
      Font.Name = 'Consolas'
      Font.Style = []
      ParentFont = False
      ReadOnly = True
      ScrollBars = ssVertical
      TabOrder = 0
    end
  end
  object pnlVideo: TPanel
    Left = 0
    Top = 102
    Width = 870
    Height = 659
    Align = alClient
    BevelOuter = bvNone
    Color = clBlack
    ParentBackground = False
    TabOrder = 2
    OnResize = pnlVideoResize
    object pbVideo: TPaintBox
      Left = 0
      Top = 0
      Width = 870
      Height = 659
      Align = alClient
      OnPaint = pbVideoPaint
    end
  end
  object StatusBar1: TStatusBar
    Left = 0
    Top = 761
    Width = 1340
    Height = 19
    Panels = <
      item
        Text = #45824#44592
        Width = 200
      end
      item
        Width = 140
      end
      item
        Width = 160
      end>
  end
  object dlgOpen: TOpenDialog
    Filter = #48708#46356#50724' '#54028#51068'|*.mp4;*.avi;*.mov;*.mkv;*.wmv;*.webm|'#47784#46304' '#54028#51068'|*.*'
    Title = #48708#46356#50724' '#54028#51068' '#49440#53469
    Left = 1252
    Top = 8
  end
end
