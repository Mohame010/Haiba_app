$ErrorActionPreference='Stop'
$out='J:\from-desktop-projects\q360education\q360education\supabase\seeds\pride_and_prejudice_complete.sql'
$repo='standardebooks/jane-austen_pride-and-prejudice'
function GetRemote([int]$n){
  $url="https://raw.githubusercontent.com/$repo/master/src/epub/text/chapter-$n.xhtml"
  for($try=1;$try -le 8;$try++){try{return (Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 90).Content}catch{if($try -eq 8){throw};Start-Sleep -Seconds ([Math]::Min(10,$try))}}
}
function Q([string]$s){'$q360text$'+$s.Replace('$q360text$','')+'$q360text$'}
$sb=[Text.StringBuilder]::new();[void]$sb.AppendLine('-- Complete public-domain import: Pride and Prejudice');[void]$sb.AppendLine('-- Source: Standard Ebooks / Jane Austen (public-domain source text).');[void]$sb.AppendLine('do $q360$');[void]$sb.AppendLine('declare v_novel_id uuid; begin');[void]$sb.AppendLine("select id into v_novel_id from public.novels where title='Pride and Prejudice' order by created_at limit 1;");[void]$sb.AppendLine("if v_novel_id is null then insert into public.novels(title,description,level,is_free,is_published) values('Pride and Prejudice','The complete public-domain novel by Jane Austen, divided into its original chapters.','advanced',true,true) returning id into v_novel_id; else update public.novels set description='The complete public-domain novel by Jane Austen, divided into its original chapters.',level='advanced',is_free=true,is_published=true where id=v_novel_id; end if;");[void]$sb.AppendLine('delete from public.novel_chapters where novel_id=v_novel_id;');[void]$sb.AppendLine('insert into public.novel_chapters (novel_id,title,sort_order,text,translation) values')
for($n=1;$n -le 61;$n++){
  [xml]$x=GetRemote $n;$m=[Xml.XmlNamespaceManager]::new($x.NameTable);$m.AddNamespace('x','http://www.w3.org/1999/xhtml');$title=$x.SelectSingleNode('//x:body//*[self::x:h1 or self::x:h2 or self::x:h3][1]',$m).InnerText.Trim();$parts=@($x.SelectNodes('//x:body//x:p',$m)|ForEach-Object{([Net.WebUtility]::HtmlDecode($_.InnerText)-replace '\s+',' ').Trim()}|Where-Object{$_});$text=$parts -join "`n`n";$row="(v_novel_id,'$($title.Replace("'","''"))',$n,$(Q $text),'')";if($n -lt 61){$row+=','}else{$row+=';'};[void]$sb.AppendLine($row);[IO.File]::WriteAllText($out,$sb.ToString()+"`nend `$q360`$;",[Text.UTF8Encoding]::new($false));Write-Host "Restored chapter $n/61"
}
