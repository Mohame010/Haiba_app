$ErrorActionPreference = 'Stop'
$out = 'J:\from-desktop-projects\q360education\q360education\supabase\seeds\pride_and_prejudice_arabic_chapters_02_04.sql'
$repo = 'standardebooks/jane-austen_pride-and-prejudice'

function Translate([string]$value) {
  $q = [uri]::EscapeDataString($value)
  $url = "https://translate.googleapis.com/translate_a/single?client=gtx&sl=en&tl=ar&dt=t&q=$q"
  for ($i=1; $i -le 4; $i++) {
    try {
      $r = Invoke-RestMethod -Uri $url -TimeoutSec 60
      $t = (($r[0] | ForEach-Object { $_[0] }) -join '').Trim()
      if ($t) { return $t }
    } catch { if ($i -eq 4) { throw }; Start-Sleep -Seconds $i }
  }
}

function Sql([string]$value) { '$q360ar$' + $value.Replace('$q360ar$', '') + '$q360ar$' }

$b = [Text.StringBuilder]::new()
[void]$b.AppendLine('-- Arabic contextual translation, Pride and Prejudice, Chapters II-IV.')
[void]$b.AppendLine('-- Machine-assisted draft; human editorial review is recommended before publication.')
[void]$b.AppendLine('do $q360$')
[void]$b.AppendLine('declare v_novel_id uuid; begin')
[void]$b.AppendLine("select id into v_novel_id from public.novels where title = 'Pride and Prejudice' order by created_at limit 1;")
[void]$b.AppendLine("if v_novel_id is null then raise exception 'Pride and Prejudice must be seeded first'; end if;")

foreach ($n in 2..4) {
  $url = "https://raw.githubusercontent.com/$repo/master/src/epub/text/chapter-$n.xhtml"
  [xml]$x = (Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 90).Content
  $ns = [Xml.XmlNamespaceManager]::new($x.NameTable); $ns.AddNamespace('x','http://www.w3.org/1999/xhtml')
  $ps = $x.SelectNodes('//x:body//x:p',$ns)
  $translated = foreach ($p in $ps) {
    $s = [Net.WebUtility]::HtmlDecode($p.InnerText) -replace '\s+',' '
    $s = $s.Trim()
    if ($s) { $t=Translate $s; Start-Sleep -Milliseconds 200; $t }
  }
  $translation = $translated -join "`n`n"
  [void]$b.AppendLine("update public.novel_chapters set translation = $(Sql $translation) where novel_id = v_novel_id and sort_order = $n;")
  Write-Host "Translated chapter $n ($($translated.Count) paragraphs)"
}
[void]$b.AppendLine('end $q360$;')
[IO.File]::WriteAllText($out,$b.ToString(),[Text.UTF8Encoding]::new($false))
Write-Host "Wrote $out"
