// node render.js <dossier three> <sortie> poses.json   (images webcam complètes)
// node render.js <dossier three> <sortie> <première graine> <nombre de planches de 64 vues>
const {chromium}=require('playwright'),http=require('http'),fs=require('fs'),path=require('path');
const [three,out,first,count]=[process.argv[2],process.argv[3],+process.argv[4],+process.argv[5]];
const root=path.join(__dirname,'../../data');
const map=u=>u.startsWith('/three/')?path.join(three,u.slice(7)):u.startsWith('/?')?path.join(__dirname,'render.html'):path.join(root,u);
const type={'.js':'text/javascript','.html':'text/html','.jpg':'image/jpeg','.png':'image/png','.json':'application/json'};
const srv=http.createServer((q,a)=>fs.readFile(map(q.url),(e,d)=>{a.writeHead(e?404:200,{'content-type':type[path.extname(map(q.url))]||'text/plain'});a.end(d)}));
srv.listen(0,'127.0.0.1',async()=>{const b=await chromium.launch({args:['--use-angle=swiftshader','--enable-unsafe-swiftshader']}),p=await b.newPage();
 p.on('pageerror',e=>{console.error(e.message);process.exit(1)});
 await p.goto(`http://127.0.0.1:${srv.address().port}/?decors=${first||0}`);await p.waitForFunction("document.title==='ok'",{timeout:60000});fs.mkdirSync(out,{recursive:true});
 if(process.argv[4].endsWith('.json')){const L=JSON.parse(fs.readFileSync(process.argv[4]));
  for(let i=0;i<L.length;i++){const u=await p.evaluate(a=>window.frame(a.R,a.t,1920,1080,70,a.plate,a.gun),L[i]);fs.writeFileSync(`${out}/${String(i).padStart(4,'0')}.jpg`,Buffer.from(u.split(',')[1],'base64'))}
  await b.close();srv.close();return}
 for(let i=first;i<first+count;i++){const r=await p.evaluate(n=>window.batch(n),i*7919+13);
  fs.writeFileSync(`${out}/${i}.jpg`,Buffer.from(r.img.split(',')[1],'base64'));fs.writeFileSync(`${out}/${i}.json`,JSON.stringify(r.meta))}
 await b.close();srv.close()});
