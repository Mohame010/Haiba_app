$ErrorActionPreference='Stop'
$out='J:\from-desktop-projects\q360education\q360education\supabase\seeds\pride_and_prejudice_arabic_chapters_02_04.sql'
function Tr([string]$s){
  $u='https://translate.googleapis.com/translate_a/single?client=gtx&sl=en&tl=ar&dt=t&q='+[uri]::EscapeDataString($s)
  $r=Invoke-RestMethod -Uri $u -TimeoutSec 120
  (($r[0]|ForEach-Object { $_[0] }) -join '')
}
function Lit([string]$s){'$q360ar$'+$s.Replace('$q360ar$','')+'$q360ar$'}
$b=[Text.StringBuilder]::new(); [void]$b.AppendLine('-- Contextual Arabic translation for Pride and Prejudice, Chapters II-IV.'); [void]$b.AppendLine('do $q360$ declare v_novel_id uuid; begin'); [void]$b.AppendLine("select id into v_novel_id from public.novels where title='Pride and Prejudice' order by created_at limit 1;")
foreach($n in 2..4){
  [xml]$x=(Invoke-WebRequest -Uri "https://raw.githubusercontent.com/standardebooks/jane-austen_pride-and-prejudice/master/src/epub/text/chapter-$n.xhtml" -UseBasicParsing -TimeoutSec 120).Content
  $m=[Xml.XmlNamespaceManager]::new($x.NameTable); $m.AddNamespace('x','http://www.w3.org/1999/xhtml')
  $parts=@($x.SelectNodes('//x:body//x:p',$m)|ForEach-Object{([Net.WebUtility]::HtmlDecode($_.InnerText)-replace '\s+',' ').Trim()}|Where-Object{$_})
  $en=$parts -join "`n`n"; Write-Host "Translating chapter $n"; $ar=Tr $en
  [void]$b.AppendLine("update public.novel_chapters set translation=$(Lit $ar) where novel_id=v_novel_id and sort_order=$n;")
}
[void]$b.AppendLine('end $q360$;'); [IO.File]::WriteAllText($out,$b.ToString(),[Text.UTF8Encoding]::new($false)); Write-Host "Wrote $out"
