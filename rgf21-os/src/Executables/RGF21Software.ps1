param (
	[switch]$Chrome,
	[switch]$Brave,
	[switch]$Firefox,
	[switch]$FirefoxDev
)

if ($Brave) {
curl.exe -LSs "https://laptop-updates.brave.com/latest/winx64" -o "BraveSetup.exe"
Start-Process -FilePath "BraveSetup.exe" -ArgumentList '/silent /install' -WindowStyle Hidden -Wait
exit
}

if ($Chrome) {
curl.exe -LSs "https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi" -o "chrome.msi"
Start-Process -FilePath "chrome.msi" -ArgumentList '/qn' -WindowStyle Hidden -Wait
exit
}

if ($Firefox) {
curl.exe -LSs "https://download.mozilla.org/?product=firefox-latest-ssl&os=win64&lang=en-US" -o "firefox.exe"
Start-Process -FilePath "firefox.exe" -ArgumentList '/S /ALLUSERS=1' -WindowStyle Hidden -Wait
exit
}

if ($FirefoxDev) {
curl.exe -LSs "https://download.mozilla.org/?product=firefox-devedition-latest-ssl&os=win64&lang=en-US" -o "firefoxsetup.exe"
Start-Process ".\FirefoxSetup.exe" -ArgumentList "/silent" -Wait
exit
}


#7zip
$sevenZipRelease = Invoke-WebRequest -Uri "https://api.github.com/repos/ip7z/7zip/releases/latest" -UseBasicParsing | ConvertFrom-Json
$sevenZip = ($sevenZipRelease.assets | Where-Object { $_.name -match "x64.exe" }).browser_download_url
curl.exe -LSs $sevenZip -o "$env:TEMP\7zip.exe"
Start-Process -Wait -FilePath "$env:TEMP\7zip.exe" -ArgumentList "/S"

#2005
curl.exe -LSs "https://download.microsoft.com/download/8/B/4/8B42259F-5D70-43F4-AC2E-4B208FD8D66A/vcredist_x64.exe" -o "$env:TEMP\vcredist_x64_2005.exe"
Start-Process -FilePath "$env:TEMP\vcredist_x64_2005.exe" -ArgumentList "/C /Q /T:$env:TEMP\VCRedits2005x64" -Wait -WindowStyle Hidden
Start-Process -FilePath "$env:TEMP\VCRedits2005x64\vcredist.msi" -ArgumentList "/quiet" -Wait -WindowStyle Hidden
curl.exe -LSs "https://download.microsoft.com/download/8/B/4/8B42259F-5D70-43F4-AC2E-4B208FD8D66A/vcredist_x86.exe" -o "$env:TEMP\vcredist_x86_2005.exe"
Start-Process -FilePath "$env:TEMP\vcredist_x86_2005.exe" -ArgumentList "/C /Q /T:$env:TEMP\VCRedits2005x86" -Wait -WindowStyle Hidden
Start-Process -FilePath "$env:TEMP\VCRedits2005x86\vcredist.msi" -ArgumentList "/quiet" -Wait -WindowStyle Hidden

#2008
curl.exe -LSs "https://download.microsoft.com/download/5/D/8/5D8C65CB-C849-4025-8E95-C3966CAFD8AE/vcredist_x64.exe" -o "$env:TEMP\vcredist_x64_2008.exe"
Start-Process -FilePath "$env:TEMP\vcredist_x64_2008.exe" -ArgumentList "/q" -Wait -WindowStyle Hidden
curl.exe -LSs "https://download.microsoft.com/download/5/D/8/5D8C65CB-C849-4025-8E95-C3966CAFD8AE/vcredist_x86.exe" -o "$env:TEMP\vcredist_x86_2008.exe"
Start-Process -FilePath "$env:TEMP\vcredist_x86_2008.exe" -ArgumentList "/q" -Wait -WindowStyle Hidden

#2010
curl.exe -LSs "https://download.microsoft.com/download/1/6/5/165255E7-1014-4D0A-B094-B6A430A6BFFC/vcredist_x64.exe" -o "$env:TEMP\vcredist_x64_2010.exe"
Start-Process -FilePath "$env:TEMP\vcredist_x64_2010.exe" -ArgumentList "/quiet /norestart" -Wait -WindowStyle Hidden
curl.exe -LSs "https://download.microsoft.com/download/1/6/5/165255E7-1014-4D0A-B094-B6A430A6BFFC/vcredist_x86.exe" -o "$env:TEMP\vcredist_x86_2010.exe"
Start-Process -FilePath "$env:TEMP\vcredist_x86_2010.exe" -ArgumentList "/quiet /norestart" -Wait -WindowStyle Hidden

#2012
curl.exe -LSs "https://download.microsoft.com/download/1/6/B/16B06F60-3B20-4FF2-B699-5E9B7962F9AE/VSU_4/vcredist_x64.exe" -o "$env:TEMP\vcredist_x64_2012.exe"
Start-Process -FilePath "$env:TEMP\vcredist_x64_2012.exe" -ArgumentList "/quiet /norestart" -Wait -WindowStyle Hidden
curl.exe -LSs "https://download.microsoft.com/download/1/6/B/16B06F60-3B20-4FF2-B699-5E9B7962F9AE/VSU_4/vcredist_x86.exe" -o "$env:TEMP\vcredist_x86_2012.exe"
Start-Process -FilePath "$env:TEMP\vcredist_x86_2012.exe" -ArgumentList "/quiet /norestart" -Wait -WindowStyle Hidden

#2013
curl.exe -LSs "https://aka.ms/highdpimfc2013x64enu" -o "$env:TEMP\vcredist_x64_2013.exe"
Start-Process -FilePath "$env:TEMP\vcredist_x64_2013.exe" -ArgumentList "/quiet /norestart" -Wait -WindowStyle Hidden
curl.exe -LSs "https://aka.ms/highdpimfc2013x86enu" -o "$env:TEMP\vcredist_x86_2013.exe"
Start-Process -FilePath "$env:TEMP\vcredist_x86_2013.exe" -ArgumentList "/quiet /norestart" -Wait -WindowStyle Hidden

#2015-2022
curl.exe -LSs "https://aka.ms/vs/17/release/vc_redist.x64.exe" -o "$env:TEMP\vc_redist_x64_2015-2022.exe"
Start-Process -FilePath "$env:TEMP\vc_redist_x64_2015-2022.exe" -ArgumentList "/quiet /norestart" -Wait -WindowStyle Hidden
curl.exe -LSs "https://aka.ms/vs/17/release/vc_redist.x86.exe" -o "$env:TEMP\vc_redist_x86_2015-2022.exe"
Start-Process -FilePath "$env:TEMP\vc_redist_x86_2015-2022.exe" -ArgumentList "/quiet /norestart" -Wait -WindowStyle Hidden

#DirectX
curl.exe -LSs "https://download.microsoft.com/download/8/4/A/84A35BF1-DAFE-4AE8-82AF-AD2AE20B6B14/directx_Jun2010_redist.exe" -o "$env:TEMP\directX.exe"
Start-Process -FilePath "$env:TEMP\directx.exe" -WindowStyle Hidden -ArgumentList "/q /c /t:`"$env:TEMP\directx`"" -Wait
Start-Process -FilePath "$env:TEMP\directx\dxsetup.exe" -WindowStyle Hidden -ArgumentList '/silent' -Wait

#OpenShell
$OpenShellRelease = Invoke-WebRequest -Uri "https://api.github.com/repos/Open-Shell/Open-Shell-Menu/releases/latest" -UseBasicParsing | ConvertFrom-Json
$OpenShell = ($OpenShellRelease.assets | Where-Object { $_.name -match "OpenShellSetup" }).browser_download_url
curl.exe -LSs $OpenShell -o "$env:TEMP\Openshell.exe"
Start-Process -Wait -FilePath "$env:TEMP\Openshell.exe" -ArgumentList "/qn ADDLOCAL=StartMenu"