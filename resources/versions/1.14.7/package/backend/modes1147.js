// SPDX-License-Identifier: AGPL-3.0-only
'use strict';
const hunts=require('./modes1147-data.json');
const SEASON='gauntlet-season5', PACK=50000000, MAX_LEVEL=9999999;
const clone=x=>JSON.parse(JSON.stringify(x));
const fail=(status,message)=>{const e=Error(message);e.status=status;throw e;};
const ok=payload=>({status:200,json:{code:null,message:'OK',payload},note:'modes1147: native season / saved progress'});
function unpack(n){if(!Number.isSafeInteger(n)||n<=PACK||n>PACK+MAX_LEVEL)fail(400,'Invalid 1.14.7 Gauntlet season/level');return n-PACK;}
function huntUrl(id){const h=hunts[id];if(!h)return'';const m=h.maps[0];return m.map+'?MaxPlayers='+h.max+(h.behemoth?'?MonsterClass='+h.behemoth:'')+(m.tod?'?TODClass='+m.tod:'')+'?HuntID='+id+(h.game?'?game='+h.game:'');}
// DF-TRIAL-BOSS-1147: 1..22 from the Game Rule (game-rules1147 sets DF_TRIAL_BOSS); 0 = this week's boss
function trialPick(){
 if(process.env.DF_VER==='forever'||/[\\/]versions[\\/]forever[\\/]/i.test(__dirname))return 0;
 const n=Number(process.env.DF_TRIAL_BOSS)||0;return Number.isInteger(n)&&n>=1&&n<=22?n:0;
}
// DF-HEROIC-ESC-1147: 1..6 from the Game Rule "Heroic Escalation" (game-rules1147 sets DF_HEROIC_ESCALATION);
// 0 = this week's. Same order as the rule's choices in rules.json.
const HEROIC_ESC=['CR19_MatchmakerHunt_Escalation_Armstrong_Heroic','CR19_MatchmakerHunt_Escalation_Thunderbird_Heroic',
 'CR19_MatchmakerHunt_Escalation_Randall_Heroic','CR19_MatchmakerHunt_Escalation_Funguy_Heroic',
 'CR19_MatchmakerHunt_Escalation_Mint_Heroic','CR19_MatchmakerHunt_Escalation_Glitter_heroic'];
// DF-HEROIC-ESC-MOD-1147: the bundled UE4SS mod HeroicEscalationPicker (F9 / F10 in game) writes its pick (0..6) to
// <game>\Archon\Binaries\Win64\ue4ss\Mods\HeroicEscalationPicker\pick.txt. Read at every escalation start, and
// only while the mod is switched on for UE4SS: ticked in ue4ss\Mods\mods.txt ("HeroicEscalationPicker : 1"), or an
// enabled.txt in its folder and not ticked off in mods.txt (a manual install). Then its pick, 0 = this week's
// included, wins over the Game Rule. null = no mod pick.
const HEROIC_MOD='HeroicEscalationPicker';
function readText(f){try{return require('fs').readFileSync(f,'utf8').replace(/^\uFEFF/,'');}catch{return null;}}
function modPick(root){
 if(!root||process.env.DF_PUBLIC_GAME==='1')return null;
 const path=require('path');
 let game=null;try{game=JSON.parse(readText(path.join(root,'config.json'))||'null')?.GameDir;}catch{}
 if(typeof game!=='string'||!game)return null;
 const mods=path.join(game,'Archon','Binaries','Win64','ue4ss','Mods');
 const list=readText(path.join(mods,'mods.txt'))||'',tick=v=>new RegExp('^\\s*'+HEROIC_MOD+'\\s*:\\s*'+v+'\\s*$','im').test(list);
 if(!tick(1)&&(tick(0)||readText(path.join(mods,HEROIC_MOD,'enabled.txt'))===null))return null;
 const m=/^\s*(\d+)\s*$/.exec(readText(path.join(mods,HEROIC_MOD,'pick.txt'))||'');
 const n=m?Number(m[1]):NaN;return Number.isInteger(n)&&n>=0&&n<=HEROIC_ESC.length?n:null;
}
// DF-HEROIC-ESC-TXT-1147: data\heroic_escalation.txt, a settings file you edit by hand: "heroic = Frost" (or a number
// 0..6, or "this week"). Read at every escalation start, so a change counts at the next Heroic without a restart.
// Made with instructions when missing. Order: the mod's pick, then this file, then the Game Rule. null = not set.
const HEROIC_NAMES=['blaze','shock','umbral','terra','frost','radiant'];
const HEROIC_TXT='# Heroic Escalation - pick which Heroic Escalation you play (Dauntless Forever 1.14.7)\r\n'+
 '#\r\n# Write one of these after "heroic =", save this file, then start the Heroic Escalation the game offers this week:\r\n'+
 '#   this week   Blaze   Shock   Umbral   Terra   Frost   Radiant\r\n'+
 '# No restart needed: it is read every time a Heroic Escalation starts. Easy and Hard escalations are not changed.\r\n'+
 '# The Escalation screen still shows this week\'s name and art. When you host, your pick is everyone\'s.\r\n'+
 '# Not used in Infinite (Forever) worlds or games open to everyone.\r\n#\r\nheroic = this week\r\n';
function txtPick(root){
 if(!root||process.env.DF_PUBLIC_GAME==='1')return null;
 const path=require('path'),file=path.join(root,'data','heroic_escalation.txt'),t=readText(file);
 if(t===null){try{require('fs').mkdirSync(path.dirname(file),{recursive:true});require('fs').writeFileSync(file,HEROIC_TXT);}catch{}return null;}
 for(const line of t.split(/\r?\n/)){
  const m=/^\s*heroic\s*[=:]\s*(.*?)\s*$/i.exec(line.replace(/#.*/,''));if(!m)continue;
  const v=m[1].toLowerCase().replace(/['"]/g,'').trim();
  if(!v||/^(this\s*week|this\s*week's|week|default|normal|0)$/.test(v))return 0;
  if(/^[1-6]$/.test(v))return Number(v);
  const i=HEROIC_NAMES.findIndex(n=>v===n||v.startsWith(n));if(i>=0)return i+1;
  return null;
 }
 return null;
}
function heroicPick(root){
 if(process.env.DF_VER==='forever'||/[\\/]versions[\\/]forever[\\/]/i.test(__dirname))return 0;
 const mod=modPick(root);if(mod!==null)return mod;
 const txt=txtPick(root);if(txt!==null)return txt;
 const n=Number(process.env.DF_HEROIC_ESCALATION)||0;return Number.isInteger(n)&&n>=1&&n<=HEROIC_ESC.length?n:0;
}
// The hunt to start for an escalation request: the client's (this week's Heroic, or an Easy/Hard one), unless it is
// a Heroic and the Game Rule picks another Heroic. Easy and Hard escalations are never changed.
function escalationHunt(id,root){
 id=String(id||'');if(!/^CR19_MatchmakerHunt_Escalation_[A-Za-z]+_heroic$/i.test(id))return id;
 const pick=heroicPick(root);
 if(!pick)return id;
 return HEROIC_ESC[pick-1];
}
function destination(b){
 if(b.gameMode!=='ISLAND')return null;
 if(b.gameType==='TRIALS'){
  let id=Array.isArray(b.hunts)&&b.hunts[0];if(!hunts[id]||id==='CR19_MatchmakerHunt_Gauntlet')return null;
  // The client's scheduled ID, unless the Game Rule "Trial boss" picks one (DF-TRIAL-BOSS-1147): same tier (Hard or
  // Elite), the picked boss. Never in Forever worlds (their own install) - those always fight the week's boss.
  const pick=trialPick();
  if(pick){const m=/^(Arena_MatchmakerHunt_(?:Hard|Elite)_New_)\d{3}$/.exec(id),alt=m&&m[1]+String(pick).padStart(3,'0');if(alt&&hunts[alt])id=alt;}
  return{city:false,label:'ISLAND/TRIALS '+(id!==b.hunts[0]?id+' (picked)':(b.playerHuntId||id)),url:huntUrl(id)};
 }
 if(b.gameType!=='GAUNTLET')return null;
 unpack(b.gauntlet_level);
 const u=huntUrl('CR19_MatchmakerHunt_Gauntlet')+'?GauntletLevel='+b.gauntlet_level;
 return{city:false,label:'ISLAND/GAUNTLET '+b.gauntlet_level,url:u};
}
function create(ctx){
 function account(req,id){const found=ctx.getPlayers().filter(p=>p.accountId===id);if(found.length!==1)fail(404,'Gauntlet account not found');const p=found[0],token=ctx.bearerOf(req);if(token&&ctx.sessions.has(token)&&ctx.playerFor(req)!==p)fail(403,'Gauntlet account does not match signed-in player');return p;}
 function saved(p){const m=p.mega1147?.gauntlet1147?.[SEASON];return m||{completed:[],highest:0};}
 function checkSeason(s){if(s!==SEASON)fail(404,'Gauntlet season is not available in this offline setup');}
 function finish(c){const b=c.body;if(!b||typeof b!=='object'||Array.isArray(b))fail(400,'Expected Gauntlet completion');checkSeason(b.gauntlet_id);
  const n=b.level;if(!Number.isSafeInteger(n)||n<1||n>MAX_LEVEL)fail(400,'Invalid completed Gauntlet level');
  if(!Array.isArray(b.players)||!b.players.length||b.players.length>4||b.players.some(x=>typeof x!=='string')||new Set(b.players).size!==b.players.length)fail(400,'Invalid Gauntlet completion players');
  const ps=b.players.map(id=>account(c.req,id));
  for(const p of ps){const m=saved(p);if(n>m.highest+1)fail(409,'Gauntlet completion skips locked levels');}
  const changed=ps.filter(p=>!saved(p).completed.includes(n));if(!changed.length)return ok(null);
  const before=changed.map(p=>clone(p));
  try{for(const p of changed){p.mega1147??={};p.mega1147.gauntlet1147??={};const m=p.mega1147.gauntlet1147[SEASON]??={completed:[],highest:0};m.completed.push(n);m.completed.sort((a,b)=>a-b);m.highest=Math.max(m.highest,n);}ctx.saveState();}
  catch(e){changed.forEach((p,i)=>{for(const k of Object.keys(p))delete p[k];Object.assign(p,before[i]);});throw e;}
  return ok(null);
 }
 function handle(c){if(c.service!=='gauntlet')return ctx.next(c);const pth=c.path.replace(/\/$/,'');
  if(c.method==='GET'&&pth==='/config')return ok({gauntlet_id:SEASON,start_at:'2023-06-22T17:00:00.000Z',end_at:'2099-12-31T18:00:00.000Z',each_level_rewards:[],milestone_rewards:[]});
  if(c.method==='PUT'&&pth==='/process_run')return finish(c);
  let m=/^\/progression\/level_access\/([^/]+)$/.exec(pth);
  if(c.method==='GET'&&m){checkSeason(m[1]);const ids=c.url.searchParams.getAll('account_id');if(!ids.length)return{status:204};const ns=ids.map(id=>{const p=ctx.getPlayers().find(p=>p.accountId===id);return p?saved(p).highest+1:1;});return ok(Math.max(...ns));}
  m=/^\/progression\/([^/]+)\/([^/]+)$/.exec(pth);
  if(c.method==='GET'&&m){checkSeason(m[1]);const v=saved(account(c.req,m[2]));return ok({personal_progression:v.highest,guild_progression:0});}
  m=/^\/rewards\/(personal|guild)\/([^/]+)\/([^/]+)$/.exec(pth);
  if(c.method==='GET'&&m){checkSeason(m[2]);const v=saved(account(c.req,m[3]));return ok(m[1]==='personal'?[...v.completed]:[]);}
  m=/^\/leaderboard\/(get_leaderboard|get_entry)\/([^/]+)(?:\/([^/]+))?$/.exec(pth);
  if(c.method==='GET'&&m){checkSeason(m[2]);return ok(m[1]==='get_leaderboard'?[]:null);}
  if(c.method==='POST'&&pth==='/rewards/guild'){checkSeason(c.body?.gauntlet_id);account(c.req,c.body?.account_id);return ok([]);}
  return ctx.next(c);
 }
 return{handle};
}
module.exports={create,destination,huntUrl,unpack,SEASON,escalationHunt,HEROIC_ESC,txtPick};
