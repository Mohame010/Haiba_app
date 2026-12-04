$ErrorActionPreference='Stop'
$out='J:\from-desktop-projects\q360education\q360education\supabase\seeds\pride_and_prejudice_arabic_chapters_05_10.sql'
function Tr([string]$s){
  for($try=1;$try -le 4;$try++){
    try{
      $u='https://translate.googleapis.com/translate_a/single?client=gtx&sl=en&tl=ar&dt=t&q='+[uri]::EscapeDataString($s)
      $r=Invoke-RestMethod -Uri $u -TimeoutSec 120
      $t=(($r[0]|ForEach-Object { $_[0] }) -join '').Trim()
      if($t){return $t}
    }catch{if($try -eq 4){throw};Start-Sleep -Seconds $try}
  }
}
function Lit([string]$s){'$q360ar$'+$s.Replace('$q360ar$','')+'$q360ar$'}
$b=[Text.StringBuilder]::new(); [void]$b.AppendLine('-- Contextual Arabic translation for Pride and Prejudice, Chapters V-X.'); [void]$b.AppendLine('do $q360$ declare v_novel_id uuid; begin'); [void]$b.AppendLine("select id into v_novel_id from public.novels where title='Pride and Prejudice' order by created_at limit 1;")
foreach($n in 5..10){
  [xml]$x=(Invoke-WebRequest -Uri "https://raw.githubusercontent.com/standardebooks/jane-austen_pride-and-prejudice/master/src/epub/text/chapter-$n.xhtml" -UseBasicParsing -TimeoutSec 120).Content
  $m=[Xml.XmlNamespaceManager]::new($x.NameTable); $m.AddNamespace('x','http://www.w3.org/1999/xhtml')
  $parts=@($x.SelectNodes('//x:body//x:p',$m)|ForEach-Object{([Net.WebUtility]::HtmlDecode($_.InnerText)-replace '\s+',' ').Trim()}|Where-Object{$_})
  $chunks=@(); $current=''
  foreach($part in $parts){
    if($current -and (($current.Length + $part.Length + 2) -gt 2800)){$chunks += $current; $current=''}
    $current += $(if($current){"`n`n"}else{''}) + $part
  }
  if($current){$chunks += $current}
  Write-Host "Translating chapter $n in $($chunks.Count) chunks"
  $translatedChunks = foreach($chunk in $chunks){$t=Tr $chunk; Start-Sleep -Milliseconds 300; $t}
  $ar=$translatedChunks -join "`n`n"
  [void]$b.AppendLine("update public.novel_chapters set translation=$(Lit $ar) where novel_id=v_novel_id and sort_order=$n;")
}
[void]$b.AppendLine('end $q360$;'); [IO.File]::WriteAllText($out,$b.ToString(),[Text.UTF8Encoding]::new($false)); Write-Host "Wrote $out"
