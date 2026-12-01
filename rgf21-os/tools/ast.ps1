$bad=0
foreach($f in $args){ $t=$null;$e=$null; [void][System.Management.Automation.Language.Parser]::ParseFile($f,[ref]$t,[ref]$e)
 if($e.Count){$bad++; Write-Output "FAIL $f"; $e|%{ Write-Output ("  L{0}: {1}" -f $_.Extent.StartLineNumber,$_.Message)}} else {Write-Output "ok   $f"}}
exit $bad
