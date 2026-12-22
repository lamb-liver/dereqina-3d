const {chromium}=require('playwright'),fs=require('node:fs'),url=require('node:url')
;(async()=>{
 const b=await chromium.launch({channel:'chrome',headless:true,args:['--enable-unsafe-swiftshader']})
 try{
 const page=await b.newPage()
 page.on('pageerror',e=>console.log('error',e.message))
 await page.route(/^https?:/,r=>r.abort())
 await page.goto(url.pathToFileURL(process.cwd()+'/dist/index.html').href)
 await page.evaluate(()=>{document.querySelector('#files').onchange=null})
 await page.setInputFiles('#files',process.argv[2])
 console.log(await page.evaluate(async()=> (await window.referenceCalibration.original()).label))
 const keys=await page.evaluate(()=>window.referenceCalibration.bake())
 for(const k of keys){
 if(!/^(frames\/stretch\/\d{3}\.png|masks\/stretch\.deflate)$/.test(k))continue
 fs.mkdirSync('result/'+require('path').dirname(k),{recursive:true})
 fs.writeFileSync('result/'+k,Buffer.from(await page.evaluate(k=>window.referenceCalibration.read(k),k),'base64'))
 }
 console.log(keys.length)
 } finally {await b.close()}
})()
