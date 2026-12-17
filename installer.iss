; TChat Windows kurulumu (Inno Setup)
[Setup]
AppName=TChat
AppVersion=1.0.0
AppPublisher=Turbolu
DefaultDirName={autopf}\TChat
DefaultGroupName=TChat
OutputBaseFilename=TChat-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest

[Files]
Source: "build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs

[Icons]
Name: "{group}\TChat"; Filename: "{app}\tchat.exe"
Name: "{autodesktop}\TChat"; Filename: "{app}\tchat.exe"

[Run]
Filename: "{app}\tchat.exe"; Description: "TChat'i başlat"; Flags: nowait postinstall skipifsilent
