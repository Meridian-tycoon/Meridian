# Universa one-click installer for Windows. Installs to %LOCALAPPDATA%\Universa, needs no admin rights.
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
$ref = if ($env:UNIVERSA_REF) { $env:UNIVERSA_REF } else { 'main' }
$dest = Join-Path $env:LOCALAPPDATA 'Universa'
$tmp = Join-Path $env:TEMP ('universa-' + [guid]::NewGuid())
New-Item -ItemType Directory -Force $dest, $tmp | Out-Null
Write-Host "Installing Universa into $dest"

# 1. Node.js 18+ (yours if you have it, else a private copy in Universa\node)
$node = (Get-Command node -ErrorAction SilentlyContinue).Source
if ($node -and [int]((& $node -v).TrimStart('v').Split('.')[0]) -ge 18) { Write-Host "Using Node $(& $node -v)" }
elseif (Test-Path (Join-Path $dest 'node\node.exe')) { $node = Join-Path $dest 'node\node.exe' }
else {
  $base = 'https://nodejs.org/dist/latest-v22.x'
  $line = ((Invoke-WebRequest "$base/SHASUMS256.txt" -UseBasicParsing).Content -split "`n") | Where-Object { $_ -match 'win-x64\.zip$' } | Select-Object -First 1
  $sum, $file = $line -split '\s+'
  Write-Host "Downloading $file"
  Invoke-WebRequest "$base/$file" -OutFile "$tmp\node.zip" -UseBasicParsing
  if ((Get-FileHash "$tmp\node.zip" -Algorithm SHA256).Hash.ToLower() -ne $sum) { throw 'Node download failed its checksum' }
  Expand-Archive "$tmp\node.zip" "$tmp\n"
  Remove-Item -Recurse -Force (Join-Path $dest 'node') -ErrorAction SilentlyContinue
  Move-Item (Get-ChildItem "$tmp\n" -Directory | Select-Object -First 1).FullName (Join-Path $dest 'node')
  $node = Join-Path $dest 'node\node.exe'
}

# 2. Universa itself (your own games are kept)
Write-Host "Downloading Universa ($ref)"
Invoke-WebRequest "https://codeload.github.com/Meridian-tycoon/Meridian/zip/$ref" -OutFile "$tmp\src.zip" -UseBasicParsing
Expand-Archive "$tmp\src.zip" "$tmp\src"
$src = Join-Path (Get-ChildItem "$tmp\src" -Directory | Select-Object -First 1).FullName 'universa'
if (-not (Test-Path "$src\bin\universa.js")) { throw "Universa isn't on branch $ref yet" }
$app = Join-Path $dest 'app'
New-Item -ItemType Directory -Force "$app\games" | Out-Null
foreach ($d in 'bin', 'src', 'template', 'install', 'test', 'package.json', 'README.md') {
  Remove-Item -Recurse -Force (Join-Path $app $d) -ErrorAction SilentlyContinue
  Copy-Item -Recurse (Join-Path $src $d) $app
}
Get-ChildItem "$src\games" -Directory | ForEach-Object {
  $t = Join-Path "$app\games" $_.Name
  if (Test-Path $t) { Copy-Item -Force (Join-Path $_.FullName 'game.json') $t } else { Copy-Item -Recurse $_.FullName $t }
}

# 3. Launchers: universa.cmd and a Universa icon on the Desktop
Set-Content (Join-Path $dest 'universa.cmd') "@`"$node`" `"$app\bin\universa.js`" %*"
Set-Content (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Universa.cmd') "@`"$dest\universa.cmd`" app"
Remove-Item -Recurse -Force $tmp
Write-Host 'Installed. Double-click Universa on your Desktop to open it.'
Start-Process (Join-Path $dest 'universa.cmd') 'app'
