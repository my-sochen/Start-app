// First paint: the page identity must be in the HTML itself, not set later by script,
// otherwise the guide/home line-art background appears only after site-nav.js runs and jumps.
import {readFileSync,readdirSync,existsSync} from 'node:fs';
const root=new URL('..',import.meta.url).pathname;let n=0;
for(const dir of ['','en/','ru/','zh-Hans/','ja/','fr/','es/','de/'])for(const page of ['index.html','docs.html']){
  const f=root+dir+page;if(!existsSync(f))continue;
  const html=readFileSync(f,'utf8');
  if(!html.includes('<body data-page="'+page+'">')){console.error('FAIL '+dir+page+' has no static data-page');process.exit(1)}
  n++;
}
const nav=readFileSync(root+'site-nav.js','utf8');
if(!/"docs": "docs\.html"/.test(nav)||!/"index": "index\.html"/.test(nav)){console.error('FAIL pretty URL aliases missing');process.exit(1)}
console.log(n+' pages carry their identity in the HTML; pretty URL aliases present');
