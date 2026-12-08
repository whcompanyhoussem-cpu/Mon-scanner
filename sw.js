// Mon Scanner Pro V26.2: network-only release and navigation requests.
self.addEventListener('install',e=>e.waitUntil(self.skipWaiting()));
self.addEventListener('activate',e=>e.waitUntil(self.clients.claim()));
self.addEventListener('fetch',e=>{const u=new URL(e.request.url);if(e.request.method!=='GET'||u.origin!==self.location.origin||!u.href.startsWith(self.registration.scope))return;if(e.request.mode==='navigate'||/\/(index\.html|version\.json|employee_module\.js)$/.test(u.pathname))e.respondWith(fetch(e.request,{cache:'no-store'}));});
