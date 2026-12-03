# Hook PostToolUse (Edit|Write) : rappelle de mettre a jour CLAUDE.md apres une modification du code.
# Lit le JSON de l'evenement sur stdin ; n'ecrit rien si le fichier modifie n'est pas un .ps1.
$raw = [Console]::In.ReadToEnd()
try { $evt = $raw | ConvertFrom-Json } catch { exit 0 }
$path = [string]$evt.tool_input.file_path
if ($path -and $path -match '\.ps1$') {
    $msg = 'RAPPEL : le code a change (' + (Split-Path -Leaf $path) + '). Mets a jour CLAUDE.md dans cette reponse : sections concernees + une ligne datee dans "Journal des modifications".'
    $out = @{ hookSpecificOutput = @{ hookEventName = 'PostToolUse'; additionalContext = $msg } } | ConvertTo-Json -Compress
    Write-Output $out
}
exit 0
