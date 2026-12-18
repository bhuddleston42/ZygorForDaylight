const fs=require('fs'),path=require('path'),cp=require('child_process');
const root=path.resolve(__dirname,'..');
const walk=d=>fs.readdirSync(d,{withFileTypes:true}).flatMap(e=>e.name==='.git'||e.name==='.release'?[]:e.isDirectory()?walk(path.join(d,e.name)):[path.join(d,e.name)]);
const files=walk(root),tocs=fs.readdirSync(root).filter(x=>x.endsWith('.toc'));
if(tocs.length!==1)throw Error('Expected one public TOC');
const toc=fs.readFileSync(path.join(root,tocs[0]),'utf8');
// Daylight refuses required plugins before their module or profile events run.
const field=key=>toc.match(new RegExp('^## '+key+':[ \\t]*([^\\r\\n]+)','m'))?.[1].trim();
if(!field('Title')?.endsWith(' (DaylightUI Plugin)'))throw Error('Missing DaylightUI plugin title tag');
if(field('Category')!=='DaylightUI Plugins'||field('Group')!==path.basename(tocs[0],'.toc'))throw Error('Invalid DaylightUI plugin category or group');
const version=toc.match(/^## Version:\s*(.+)$/m)?.[1].trim();
if(!/^\d+\.\d+\.\d+$/.test(version))throw Error('Use a stable release version');
if(!toc.match(/^## Interface:\s*(.+)$/m)?.[1].split(',').some(x=>x.trim()==='16001'))throw Error('Expected Forever client 16001');
if(process.env.GITHUB_REF_TYPE==='tag'&&process.env.GITHUB_REF_NAME!=='v'+version)throw Error('Tag and TOC version differ');
if(/^## DefaultState:\s*disabled/m.test(toc))throw Error('Public addon should not default disabled');
for(const line of toc.split(/\r?\n/)){
 if(!line.trim()||line.startsWith('#'))continue;
 const relative=line.trim().replaceAll('\\','/');
 if(relative==='Bindings.xml')throw Error('Forever loads Bindings.xml automatically');
 if(!fs.existsSync(path.join(root,relative)))throw Error('Missing TOC file: '+relative);
}
for(const file of files.filter(x=>x.endsWith('.xml'))){
 const content=fs.readFileSync(file,'utf8');
 for(const match of content.matchAll(/<(?:Script|Include)\s+file="([^"]+)"/g)){
  const target=path.join(path.dirname(file),match[1].replaceAll('\\','/'));
  if(!fs.existsSync(target))throw Error('Missing XML include '+target);
 }
}
const lua=process.env.LUAC||'luac5.1';
for(const file of files.filter(x=>x.endsWith('.lua'))){
 const r=cp.spawnSync(lua,['-p',file],{encoding:'utf8'});
 if(r.error||r.status!==0)throw Error(file+': '+(r.error||r.stderr));
}
for(const file of files.filter(x=>x.endsWith('.lua')&&!x.includes(path.sep+'tests'+path.sep))){
 const content=fs.readFileSync(file,'utf8');
 if(/Barsaion Daylight|C:\\Users\\brian|Account\\BARAIUS|Player-6794-03C93091/.test(content))throw Error('Personal setup in public code: '+file);
 if(/token=[A-Za-z0-9_-]{20,}|gh[pousr]_[A-Za-z0-9]{20,}/.test(content))throw Error('Possible credential in '+file);
}
for(const name of ['README.md','CHANGELOG.md','.pkgmeta'])if(!fs.existsSync(path.join(root,name)))throw Error('Missing '+name);
if(!fs.existsSync(path.join(root,'LICENSE'))&&!fs.existsSync(path.join(root,'LICENSE.txt')))throw Error('Missing license');
console.log('PASS: '+tocs[0]+' '+version+'; TOC/XML paths, Lua syntax, stable tag and public-package checks');
