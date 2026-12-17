; Compiled from the project root by installer/build.ps1
[Setup]
AppId={{8E5F29A4-7C1D-4E8B-9A32-6F1D0C4B8E71}
AppName=StageView
AppVersion={#ProductVersion}
AppVerName=StageView {#ProductVersion}
AppPublisher=StageView
VersionInfoVersion={#VersionFourPart}
VersionInfoDescription=StageView 安装程序
DefaultDirName={localappdata}\Programs\StageView
DefaultGroupName=StageView
UsePreviousAppDir=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
AppMutex=Local\StageViewSingleInstanceMutex
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\stageview.exe
UninstallDisplayName=StageView
OutputDir=..\build\distribution
OutputBaseFilename=StageView-{#BuildName}-Setup-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
WizardResizable=no
WizardSizePercent=110
WizardSmallImageFile=..\build\installer-art\mark.bmp
WizardImageFile=..\build\installer-art\side.bmp
DisableWelcomePage=yes
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=no
DisableFinishedPage=no
CloseApplications=no
RestartApplications=no
ShowLanguageDialog=no

[LangOptions]
LanguageName=简体中文
LanguageID=$0804
DialogFontName=Microsoft YaHei UI
DialogFontSize=10
WelcomeFontName=Microsoft YaHei UI
TitleFontName=Microsoft YaHei UI

[Messages]
SetupAppTitle=StageView 安装程序
SetupWindowTitle=安装 %1
WizardReady=StageView    {#ProductVersion}
ReadyLabel1=更好的跨平台视频展台软件
ReadyLabel2a=安装仅对当前用户生效，无需管理员权限
ReadyLabel2b=安装仅对当前用户生效，无需管理员权限
ButtonInstall=一键安装
ButtonCancel=取消
ButtonBack=上一步
ButtonNext=下一步
ButtonFinish=完成
WizardInstalling=正在安装 StageView
InstallingLabel=稍等片刻，正在部署 StageView 原生展台。
FinishedHeadingLabel=StageView 已安装
FinishedLabel=连接实物展台摄像头即可直接全屏使用。
FinishedLabelNoIcons=准备就绪，可以打开 StageView 了。
SetupAppRunningError=%1 还在运行，请先退出后继续安装。
UninstallAppRunningError=请先退出 %1，再继续卸载。
ConfirmUninstall=确定卸载 %1 吗？
UninstallAppTitle=卸载 StageView
UninstallAppFullTitle=卸载 %1
UninstalledAll=已卸载 %1。

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{userprograms}\StageView"; Filename: "{app}\stageview.exe"; WorkingDir: "{app}"
Name: "{userdesktop}\StageView"; Filename: "{app}\stageview.exe"; WorkingDir: "{app}"

[Run]
Filename: "{app}\stageview.exe"; WorkingDir: "{app}"; Description: "立即打开 StageView"; Flags: nowait postinstall skipifsilent
