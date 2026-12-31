// The CLI owns search, argument validation, recipes, and all geometry.
// This adapter can supply pinned JSON data only. Never use query text as a URL.
import * as shelfFS from 'node:fs';
import { createHash as shelfHash } from 'node:crypto';

function portableHost({revision, entries}) {
  const root = 'https://raw.githubusercontent.com/vivaciel/moon-asset-forge/' + revision + '/';
  const cache = '.forge-cache';
  const stat = path => shelfFS.lstatSync(path, {throwIfNoEntry:false});
  const recipes = entries.filter(e => e.info.format === 1);
  const key = e => (e.info.namespace ?? e.name) + '@' + (e.info.version ?? '1');
  const scope = id => id.split(':')[0] + '@' + id.split('@').at(-1);
  const digest = data => shelfHash('sha256').update(data).digest('hex');

  function ensureCache() {
    if (!stat(cache)) shelfFS.mkdirSync(cache, {recursive:true});
    if (!stat(cache)?.isDirectory()) throw Error(cache + ' 需要真实目录');
  }

  async function load(entry) {
    const path = cache + '/' + entry.sha256 + '.json';
    const check = data => {
      if (data.length !== entry.size || digest(data) !== entry.sha256)
        throw Error(entry.path + ' 校验失败，请检查来源或移走损坏的 ' + path);
      return JSON.parse(data);
    };
    if (entry.inline !== undefined) return check(Buffer.from(entry.inline));
    const dir = stat(cache);
    if (dir && !dir.isDirectory()) throw Error(cache + ' 需要真实目录');
    const file = stat(path);
    if (file) {
      if (!file.isFile() || file.size !== entry.size) throw Error('缓存无效，请检查 ' + path);
      return check(shelfFS.readFileSync(path));
    }
    if (process.env.FORGE_OFFLINE === '1')
      throw Error('离线缺少 ' + entry.path + '，可将原文件放在此相对路径，或联网后重试。');
    let bytes;
    try {
      const res = await fetch(root + entry.path, {redirect:'error', signal:AbortSignal.timeout(15000)});
      if (!res.ok) throw Error('HTTP ' + res.status);
      bytes = Buffer.alloc(entry.size);
      let pos = 0;
      for await (const chunk of res.body) {
        bytes.set(chunk, pos);
        pos += chunk.length;
      }
      if (pos !== bytes.length) throw Error('文件不完整');
    } catch (error) {
      throw Error('GitHub 读取失败 (' + error.message + ')。可手动保存 ' + root + entry.path + ' 到 ' + entry.path);
    }
    const doc = check(bytes);
    ensureCache();
    try {
      shelfFS.writeFileSync(path, bytes, {flag:'wx'});
    } catch (error) {
      if (error.code !== 'EEXIST') throw error;
      return load(entry);
    }
    return doc;
  }

  // Follow just the selected definitions. A file may contain many other
  // props, each with their own references. Loading a pier needn't load a cafe.
  function definitions(doc, name) {
    const scope = doc.namespace ?? name;
    const version = doc.version ?? '1';
    return (doc.assets ?? []).map(item => {
      const links = item.ref ? [item.ref] : [];
      for (const row of item.children ?? []) {
        for (const child of row.mix ?? [row]) if (child.asset)
          links.push(scope + ':' + child.asset + '@' + version);
      }
      return [scope + ':' + item.id + '@' + version, links];
    });
  }

  // A project namespace/version shadows its entire published counterpart.
  // Only browsing sees the abbreviated entries. Building always gets real data.
  const byPath = new Map(entries.map(e => [e.path,e]));
  const present = entry => {
    const folder = stat(entry.path.split('/')[0]);
    return (folder && !folder.isDirectory()) || stat(entry.path);
  };
  function available(rows) {
    const occupied = new Set(rows.map(r => scope(r.id)));
    return recipes.filter(e => !occupied.has(key(e)) && !present(e));
  }

  let docs, browsing, picked;
  async function prepare([, command, ...args], inventory) {
    docs = [];
    picked = new Map();
    browsing = command === 'search' || command === 'shelf' || (command === 'list' && args.length<2);
    const wanted = new Set(), inputs = new Set(), extra = new Set();
    const value = flag => args.includes(flag) ? args[args.indexOf(flag)+1] : undefined;
    const addCard = (folder, id) => {
      if (!id || id === 'none') return;
      const path = id.endsWith('.json') ? id : folder + '/' + id + '.json';
      if (path.startsWith(folder+'/')) extra.add(path);
    };
    if (['show','locate','build'].includes(command))
      addCard('art',value('--art'));
    if (command === 'guide' && args[0] === '--short' && /^(art|scenes)\//.test(args[1]))
      inputs.add(args[1]);
    if (command === 'style') {
      addCard('styles',args.length===1 ? args[0] : args[1]);
      if (args.length>=3) inputs.add(args[0]);
    }
    if (['place','adopt','borrow'].includes(command)) {
      addCard('shelf',args[0]);
      inputs.add(args[1]);
    }
    if (command === 'show') {
      const unit = id => {
        if (id?.startsWith('@')) inputs.add(id.slice(1));
        else if (id?.includes(':')) wanted.add(id);
      };
      for (const id of args) {
        if (id.startsWith('--')) break;
        unit(id);
      }
      unit(value('--with'));
      if (value('--into')) inputs.add(value('--into'));
    } else if (command === 'reapply') {
      inputs.add(args[0]);
      inputs.add(args[1]);
      if (value('--base')) inputs.add(value('--base'));
    } else if (['build','check','layout','freeze','locate','find','pack','collect','focus','slots','surface','frames','overview'].includes(command)) {
      inputs.add(args[0]);
    } else if (command === 'list' && args.length===2) inputs.add(args[1]);

    // Only exact names from the bundled manifest can cause network access.
    // Project paths and the contents of user files never enter a request.
    async function select(path) {
      const entry = byPath.get(path);
      if (!entry || present(entry)) return;
      const doc = await load(entry);
      picked.set(path, JSON.stringify(doc));
      return doc;
    }
    for (const path of extra) await select(path);
    for (const path of inputs) {
      if (!path || path==='-' || /\.obj$/i.test(path)) continue;
      let doc = await select(path);
      if (!doc) {
        try {
          if (!shelfFS.statSync(path).isFile()) continue;
          doc = JSON.parse(shelfFS.readFileSync(path));
        } catch { continue; } // The regular CLI reports input errors.
      }
      if (doc?.format==='forge-scene@1' && byPath.has(doc.recipe)) inputs.add(doc.recipe);
      if (command==='guide') continue;
      const items = Array.isArray(doc?.assets) ? doc.assets : Object.values(doc?.parts ?? {});
      for (const item of [doc,...items]) if (typeof item?.ref==='string') wanted.add(item.ref);
    }
    if (!wanted.size || browsing) return;
    const raw = inventory();
    if (!raw) return;
    const rows = JSON.parse(raw);
    const links = new Map(), sources = new Map();
    for (const entry of available(rows)) {
      for (const [id, refs] of definitions(entry.info, entry.name)) {
        links.set(id, refs);
        sources.set(id, entry);
      }
    }
    const files = new Map(rows.map(r => [r.id, r.file]));
    const selected = new Set();
    for (const id of wanted) {
      if (files.has(id) && !links.has(id)) {
        const doc = JSON.parse(shelfFS.readFileSync(files.get(id)));
        for (const [key, refs] of definitions(doc, id.split(':')[0])) links.set(key, refs);
      }
      if (sources.has(id)) selected.add(sources.get(id));
      for (const ref of links.get(id) ?? []) wanted.add(ref);
    }
    for (const entry of selected) docs.push([entry.path, entry.name, await load(entry)]);
  }

  // Resolve at most one page. Reuse the normal loader, validated examples,
  // palette rules and rasterizer. The only new file is the contact sheet.
  async function sheet(page, {stock}, inventory, draw) {
    const images = [], order = [];
    let yard;
    for (const [i,hit] of page.hits.entries()) {
      const {kind,next,id} = hit;
      const profile = kind === 'art' || kind === 'render';
      const flags = profile ? ['--' + kind + '=' + next[2]] : [];
      if (['forge/tree@1.2.0','forge/tree@1.3.0','forge/tree@1.4.0','forge/tree@1.5.0'].includes(id)) flags.push('--eye','0.22','0.11','1');
      if (id==='forge/grass@1.1.0') flags.push('--eye','0.4','0.28','1');
      const request = profile ? ['build','-', '--'+kind, next[2]] :
        kind === 'scene' ? ['show','@'+next[2]] :
        kind === 'kept' ? ['place',id,'-'] :
        next[0] === 'show' && ['--example','--draft'].includes(next[2]) &&
          !next[1].startsWith('@') && !next[4]?.startsWith('@') ? next : [];
      try {
        await prepare(['forge',...request], inventory);
        const obj = profile && yard ? yard : draw(i);
        if (!obj.startsWith('# MoonAssetForge')) {
          hit.skipped = obj || '需要具体输入，按 next 查看';
          continue;
        }
        if (profile) yard = obj;
        const tile = portablePreview({obj, flags, lights:stock, ranges:[],input:'scene.obj',view:'preview.json'},picked);
        images.push(tile);
        order.push(id);
      } catch (error) {
        hit.skipped = error.message;
      }
    }
    if (images.length) {
      const png = portableContactSheet(images);
      const name = cache + '/preview-' + digest(png) + '.png';
      ensureCache();
      const file = stat(name);
      if (!file) shelfFS.writeFileSync(name,png,{flag:'wx'});
      else if (!file.isFile() || file.size !== png.length || !shelfFS.readFileSync(name).equals(png))
        throw Error('缩略图缓存异常，请检查 ' + name);
      page.preview = name;
      page.leftToRight = order;
    } else {
      page.preview = null;
      page.hint = '本页未出图。查看各项 skipped，或直接按 next 继续。';
    }
    console.log(JSON.stringify(page));
  }

  const failure = error => {
    console.error('error: ' + error.message);
    process.exitCode = 1;
  };
  return {
    sheet: (...args) => sheet(...args).catch(failure),
    async start(args, inventory, run) {
      try {
        await prepare(args, inventory);
        run();
      } catch (error) {
        failure(error);
      }
    },
    request(op, value) {
      switch (op) {
        case 'enabled': return 'yes';
        case 'intro': return JSON.stringify({
          next:['search','自由起形','--out','草稿.json','--preview'],
          hint:'把 next 接在 node forge.mjs 后。可换成「树 林地」或「松树 林地」。已有稿用 guide --short 路径。',
          library:'直接 search 看全貌，search 随便看看 换一组。浏览离线，选用缺少的素材或画风时从 GitHub 取 JSON。'
        });
        case 'recipes': return docs.length ? JSON.stringify(docs) : '';
        case 'browsing': return browsing ? 'yes' : '';
        case 'index': return JSON.stringify(available(JSON.parse(value)).map(e => [e.path,e.name,e.info]));
        case 'cards': return JSON.stringify(entries.filter(e => e.path.startsWith(value+'/') && !present(e)).map(e => e.info));
        case 'data': return picked.get(value) ?? '';
        case 'preview':
          try { portablePreview(JSON.parse(value), picked); return ''; }
          catch (error) { return error.message || '预览失败'; }
        default: return '';
      }
    }
  };
}
