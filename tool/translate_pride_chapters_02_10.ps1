param(
  [string]$NovelSql = (Join-Path $PSScriptRoot '..\supabase\seeds\pride_and_prejudice_complete.sql'),
  [string]$OutputSql = (Join-Path $PSScriptRoot '..\supabase\seeds\pride_and_prejudice_arabic_chapters_02_10.sql')
)

$ErrorActionPreference = 'Stop'
$source = [System.IO.File]::ReadAllText((Resolve-Path $NovelSql), [System.Text.Encoding]::UTF8)
$rowPattern = '(?s)\(v_novel_id, ''([^'']+)'', (\d+), \$q360text\$(.*?)\$q360text\$, ''''\)'
$rows = [regex]::Matches($source, $rowPattern)

function Translate-Text([string]$text) {
  $encoded = [uri]::EscapeDataString($text)
  $url = "https://translate.googleapis.com/translate_a/single?client=gtx&sl=en&tl=ar&dt=t&q=$encoded"
  for ($attempt = 1; $attempt -le 4; $attempt++) {
    try {
      $response = Invoke-RestMethod -Uri $url -TimeoutSec 90
      $translated = ($response[0] | ForEach-Object { $_[0] }) -join ''
      if ($translated.Trim()) { return $translated.Trim() }
    } catch {
      if ($attempt -eq 4) { throw }
      Start-Sleep -Seconds (2 * $attempt)
    }
  }
  throw 'Translation service returned an empty result.'
}

function SqlText([string]$text) {
  return '$q360ar$' + $text.Replace('$q360ar$', '$q360ar$ || ''$q360ar$'' || $q360ar$') + '$q360ar$'
}

$output = [System.Text.StringBuilder]::new()
[void]$output.AppendLine('-- Arabic contextual translation for Pride and Prejudice, Chapters II-X.')
[void]$output.AppendLine('-- Generated with machine translation and should receive human editorial review before publication.')
[void]$output.AppendLine('do $q360$')
[void]$output.AppendLine('declare v_novel_id uuid;')
[void]$output.AppendLine('begin')
[void]$output.AppendLine("  select id into v_novel_id from public.novels where title = 'Pride and Prejudice' order by created_at limit 1;")
[void]$output.AppendLine('  if v_novel_id is null then raise exception ''Pride and Prejudice must be seeded first''; end if;')

foreach ($match in $rows) {
  $order = [int]$match.Groups[2].Value
  if ($order -lt 2 -or $order -gt 10) { continue }
  $chapterText = $match.Groups[3].Value.Trim()
  $paragraphs = $chapterText -split "(?:`r?`n){2,}" | Where-Object { $_.Trim() }
  $translatedParagraphs = foreach ($paragraph in $paragraphs) {
    Write-Host "Chapter $order paragraph $($translatedParagraphs.Count + 1)/$($paragraphs.Count)"
    $result = Translate-Text $paragraph.Trim()
    Start-Sleep -Milliseconds 250
    $result
  }
  $translation = $translatedParagraphs -join "`n`n"
  [void]$output.AppendLine("  update public.novel_chapters set translation = $(SqlText $translation) where novel_id = v_novel_id and sort_order = $order;")
}

[void]$output.AppendLine('end $q360$;')
[System.IO.File]::WriteAllText($OutputSql, $output.ToString(), [System.Text.UTF8Encoding]::new($false))
Write-Host "Wrote $OutputSql"
