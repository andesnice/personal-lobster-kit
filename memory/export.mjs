// Explicit snapshot export. Never pushes Git or reads an entire workspace recursively.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import {fileURLToPath} from 'node:url';
const hash=b=>crypto.createHash('sha256').update(b).digest('hex');
function relativeName(value){
 if(typeof value!=='string'||!value||value.includes('\\')||path.isAbsolute(value)||value.split('/').some(s=>!s||s==='.'||s==='..'||s.startsWith('.'))||!value.endsWith('.md'))throw Error('Only safe relative Markdown paths are allowed');
 if(value.split('/').some(s=>/^(?:USER|MEMORY|STATUS)\.md$/i.test(s)||/^(?:memory|secrets|sessions|logs|inbox|evidence|backups)$/i.test(s)))throw Error('Private/runtime sources are excluded');
 return value;
}
function noLinks(value){let cursor=path.parse(value).root;for(const part of value.slice(cursor.length).split(path.sep).filter(Boolean)){cursor=path.join(cursor,part);if(fs.existsSync(cursor)&&fs.lstatSync(cursor).isSymbolicLink())throw Error('Linked paths refused');}}
function clean(text){
 const patterns=[/-----BEGIN [A-Z ]*PRIVATE KEY-----/,/\b(?:sk-|gh[opusr]_|github_pat_)[A-Za-z0-9_\-]{20,}/,/\b(?:ntn_|secret_)[A-Za-z0-9]{20,}/,/https:\/\/(?:discord(?:app)?\.com\/api\/webhooks|[^\s/]*hooks[^\s/]*\/)/i,/[A-Za-z0-9_-]{23,28}\.[A-Za-z0-9_-]{6,7}\.[A-Za-z0-9_-]{27,}/,/^\s*(?:[A-Z_]*(?:TOKEN|API_KEY|PASSWORD|SECRET))\s*[:=]\s*\S{12,}/m];
 if(patterns.some(p=>p.test(text)))throw Error('Credential-like source rejected; nothing exported');
 return text.replace(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi,'[email omitted]');
}
export function exportNotes({root,manifest,output,write=false}){
 root=fs.realpathSync(root);output=path.resolve(output);noLinks(output);
 if(output===root||output.startsWith(root+path.sep))throw Error('Use an output directory outside the source workspace');
 const config=JSON.parse(fs.readFileSync(manifest,'utf8'));if(!Array.isArray(config.files)||!config.files.length)throw Error('An explicit nonempty files allowlist is required');
 const records=[],seen=new Set(),planned=new Map();
 for(const entry of config.files){
  const source=relativeName(entry.source),target=relativeName(entry.target),key=target.toLowerCase();
  if(seen.has(key))throw Error('Duplicate case-insensitive target');seen.add(key);
  const file=path.join(root,source);noLinks(file);const bytes=fs.readFileSync(file);if(bytes.includes(0))throw Error('Binary sources refused');
  const sha=hash(bytes),body=clean(bytes.toString('utf8'));
  planned.set('vault/文件/'+target,'> Generated snapshot; edit the source, not this copy.\n> Source: '+source+'\n> SHA256: '+sha+'\n\n'+body);
  records.push({source,target,sha256:sha});
 }
 planned.set('vault/首頁.md','# 我的文件索引\n\n這些是明列來源的展示快照，不是第二份業務正本。\n\n'+records.map(r=>'- ['+r.target.replace(/[\[\]]/g,'')+']('+encodeURI('文件/'+r.target)+')').join('\n')+'\n');
 planned.set('.gitignore','vault/.obsidian/\nvault/.trash/\n');
 planned.set('snapshot-manifest.json',JSON.stringify({schema:1,files:records},null,2)+'\n');
 // Read and validate everything before creating any output.
 if(fs.existsSync(output)){
  noLinks(output);const actual=[];function walk(dir){for(const f of fs.readdirSync(dir,{withFileTypes:true})){const name=path.join(dir,f.name);if(f.isSymbolicLink())throw Error('Linked output refused');if(f.isDirectory())walk(name);else actual.push(path.relative(output,name).split(path.sep).join('/'));}}walk(output);
  if(actual.length!==planned.size||actual.some(f=>!planned.has(f)||fs.readFileSync(path.join(output,f),'utf8')!==planned.get(f)))throw Error('Existing output differs; use a new export directory, then review its diff');
  return {files:records.length,changed:0,written:false};
 }
 if(!write)return {files:records.length,changed:planned.size,written:false};
 for(const record of records){if(hash(fs.readFileSync(path.join(root,record.source)))!==record.sha256)throw Error('Source changed during export');}
 fs.mkdirSync(path.dirname(output),{recursive:true});const staging=fs.mkdtempSync(path.join(path.dirname(output),'.note-export-'));
 try{for(const [name,text]of planned){const file=path.join(staging,name);fs.mkdirSync(path.dirname(file),{recursive:true});fs.writeFileSync(file,text,{flag:'wx'});}if(fs.existsSync(output))throw Error('Output appeared concurrently');fs.renameSync(staging,output);}finally{if(fs.existsSync(staging))fs.rmSync(staging,{recursive:true});}
 return {files:records.length,changed:planned.size,written:true};
}
if(process.argv[1]&&path.resolve(process.argv[1])===fileURLToPath(import.meta.url)){
 try{const [root,manifest,output,...flags]=process.argv.slice(2);if(!root||!manifest||!output||flags.some(f=>f!=='--write'))throw Error('Usage: node export.mjs SOURCE_ROOT ALLOWLIST.json NEW_OUTPUT [--write]');console.log(JSON.stringify(exportNotes({root,manifest,output,write:flags.includes('--write')})));}catch(e){console.error(e.message);process.exitCode=1;}
}
