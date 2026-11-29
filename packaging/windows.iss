[Setup]
AppId=io.github.suyh1.record-everything
AppName=Record Everything
AppVersion={#BuildVersion}
DefaultDirName={localappdata}\Programs\Record Everything
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\record_everything.exe
OutputDir=..\dist
OutputBaseFilename=record-everything-{#BuildVersion}-windows-x64
Compression=lzma2
SolidCompression=yes

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"

[Icons]
Name: "{userprograms}\Record Everything"; Filename: "{app}\record_everything.exe"
