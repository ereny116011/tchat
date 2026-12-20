; TChat Windows kurulumu (Inno Setup)
[Setup]
AppName=TChat
AppId={{8F3A6C2E-4B1D-4E7A-9C5F-2D6A1B8E3F40}
AppVersion=1.0.28
AppPublisher=Turbolu
DefaultDirName={autopf}\TChat
DefaultGroupName=TChat
OutputBaseFilename=TChat-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest

[Files]
Source: "build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{group}\TChat"; Filename: "{app}\tchat.exe"
Name: "{autodesktop}\TChat"; Filename: "{app}\tchat.exe"

[Run]
Filename: "{app}\tchat.exe"; Description: "TChat'i başlat"; Flags: nowait postinstall skipifsilent
