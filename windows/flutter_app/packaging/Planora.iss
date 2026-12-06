#ifndef BundleDir
  #error BundleDir must point to a Windows Flutter release bundle
#endif
#ifndef PackageArch
  #define PackageArch "x64"
#endif
#ifndef OutputFolder
  #define OutputFolder "."
#endif

[Setup]
AppId=Planora.Flutter.Windows
AppName=Planora
AppVersion=2.5.6
AppPublisher=Planora
DefaultDirName={localappdata}\Programs\Planora Flutter
DefaultGroupName=Planora
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir={#OutputFolder}
OutputBaseFilename=Planora-2.5.6-Windows-{#PackageArch}-Setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\planora.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
#if PackageArch == "arm64"
ArchitecturesAllowed=arm64
ArchitecturesInstallIn64BitMode=arm64
#else
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
#endif

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "chinesesimp"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"

[Files]
Source: "{#BundleDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "reminders.ps1"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Planora (Flutter)"; Filename: "{app}\planora.exe"; AppUserModelID: "Planora.Desktop"

[Run]
Filename: "{app}\planora.exe"; Description: "{cm:LaunchProgram,Planora}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File ""{app}\reminders.ps1"" -Mode Remove"; Flags: runhidden; RunOnceId: "RemovePlanoraReminderSchedule"
