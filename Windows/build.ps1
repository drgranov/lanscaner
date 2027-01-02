$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$arguments = @(
  '/nologo', '/target:winexe', '/platform:x64', '/optimize+', '/codepage:65001',
  '/out:lanscaner.exe', '/win32icon:App.ico',
  '/reference:System.Security.dll', '/reference:System.Windows.Forms.dll', '/reference:System.Drawing.dll',
  '/reference:System.Web.Extensions.dll', '/reference:Microsoft.VisualBasic.dll',
  '/resource:..\vendors.json,vendors', '/resource:..\Registries\MA-M.json,MA-M',
  '/resource:..\Registries\MA-S.json,MA-S', '/resource:..\Registries\IAB.json,IAB',
  '/resource:..\Languages.json,Languages',
  'Program.cs', 'Lanscaner.cs', 'GlassButton.cs', 'Workspace.cs', 'History.cs',
  'Actions.cs', 'Store.cs', 'Sources.cs', 'Connector.cs', 'Integrations.cs', 'Model.cs', 'Strings.cs', 'ModelTests.cs', 'Registry.cs', 'Routers.cs', 'Discovery.cs', 'Services.cs', 'DeviceRows.cs', 'NetworkMap.cs'
)
& $csc @arguments
if ($LASTEXITCODE -ne 0) { throw 'Compilation failed' }
$run = Start-Process -FilePath "$PSScriptRoot\lanscaner.exe" -ArgumentList '--self-test' -PassThru -Wait
Get-Content -LiteralPath test-result.txt
if ($run.ExitCode -ne 0) { throw 'Windows self-test failed' }
Compress-Archive -LiteralPath lanscaner.exe -DestinationPath ../lanscaner-Windows-x64.zip -Force
