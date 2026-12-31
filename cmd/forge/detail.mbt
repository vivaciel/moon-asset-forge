///|
fn default_detail(book : @core.Catalog) -> Json {
  let sources : @core.Params = {
    "forge/rounded-box@1": { "params": { "segments": 1 } },
  }
  if book.contains("forge/surface@1") {
    sources["forge/surface@1"] = { "params": { "stepsU": 16, "stepsV": 8 } }
  }
  {
    "format": "forge-detail@1",
    "id": "standard@1",
    "purpose": if book.contains("forge/surface@1") {
      "远处减少倒角和曲面细分，保留所有部件"
    } else {
      "远处减少倒角细分，保留所有部件"
    },
    "tags": ["精度", "细分", "LOD"],
    "sources": Json::object(sources),
    "onExceed": "reject",
  }
}

///|
fn detail_example() -> Json {
  {
    "format": "forge-detail@1",
    "id": "luggage@1",
    "purpose": "旅行箱远景保留主锁扣，减少倒角细分，省去铆钉",
    "tags": ["精度", "远景", "旅行箱", "LOD"],
    "sources": {
      "forge/rounded-box@1": { "params": { "segments": 1 } },
      "forge/lathe@1.0.0": { "hide": true },
    },
    "paths": {
      "pair/r0c0/boss": { "keep": true },
      "pair/r0c1/boss": { "keep": true },
    },
    "budget": { "triangles": 15000, "prototypes": 18, "bytes": 700000 },
    "onExceed": "reject",
  }
}

///|
fn detail_read(key : String) -> (Json, @core.Params) raise {
  let path = "policies/" + key + ".json"
  if key.contains("/") || !indexed_file(path, "policy") {
    raise @core.Invalid(
      "missing policy " +
      key +
      ", copy the exact version to policies/NAME@VERSION.json",
    )
  }
  let policy = read(path)
  guard @recipe.detail_info(policy) is Object(info) &&
    info.get("id") == Some(Json::string(key)) else {
    raise @core.Invalid(path + ": policy id must match file name and version")
  }
  (policy, info)
}

///|
fn detail_index(issues : Array[String]) -> Array[@core.Params] raise {
  let rows = []
  if @fs.path_exists("policies") &&
    @fs.kind("policies", follow_symlink=false) == @fs.Directory {
    let files = @fs.read_dir("policies").to_owned() catch {
      _ => {
        issues.push("policies/")
        return rows
      }
    }
    files.sort()
    for name in files {
      guard name.strip_suffix(".json") is Some(key) && key.contains("@") else {
        continue
      }
      rows.push(detail_read(key.to_owned()).1) catch {
        _ => issues.push("policies/" + name)
      }
    }
  }
  rows
}

///|
fn detail_command(book : @core.Catalog, rest : ArrayView[String]) -> Unit raise {
  let usage = "detail FILE NEW [--level near|far] [--policy NAME@VERSION|@FILE|JSON] [--style FILE]"
  match rest {
    [] | ["--help"] => {
      let issues = []
      let installed = detail_index(issues)
      let card : Json = {
        "usage": usage,
        "example": "forge detail --example > policy.json && forge detail examples/luggage.json output --level far --policy @policy.json --style worlds/lacquer.json",
        "defaultLevel": "near",
        "defaultPolicy": default_detail(book),
        "far": "sources → assets → paths，params 限制计数或 detail（0 到 1），hide 只隐藏本件网格，keep 保留本件。已有实例编辑的字段优先。",
        "budget": "triangles、vertices、prototypes、bytes 任填，超限默认拒绝。onExceed=far 允许从近档重试一次。",
        "reuse": "复制精度策略到 policies/名称@版本.json，用 detail 名称@版本 查看。详见 docs/detail-level.md",
        "installed": installed.map(m => m["id"]),
        "invalidPolicies": issues,
      }
      println(card.stringify(escape_slash=false))
    }
    ["--example"] => {
      let policy = detail_example()
      ignore(@recipe.detail_info(policy))
      println(policy.stringify(escape_slash=false))
    }
    [key] if !key.has_prefix("--") => {
      let (policy, info) = detail_read(key)
      info["policy"] = policy
      info["next"] = [
        "detail", "FILE", "NEW", "--level", "far", "--policy", key,
      ]
      if info.get("requires") is Some(Array(ids)) {
        info["missingCode"] = Json::array(
          ids.filter(v => v is String(id) && !book.contains(id)),
        )
      }
      println(Json::object(info).stringify(escape_slash=false))
    }
    [file, dir, .. flags] if !file.has_prefix("--") && !dir.has_prefix("--") => {
      ensure_new(dir)
      let mut level = None
      let mut policy = None
      let mut style = None
      let mut i = 0
      while i + 1 < flags.length() {
        let v = flags[i + 1]
        match flags[i] {
          "--level" if level is None => level = Some(v)
          "--policy" if policy is None =>
            policy = Some(
              if v.has_prefix("@") || v.trim().has_prefix("{") {
                method_input(v)
              } else {
                detail_read(v).0
              },
            )
          "--style" if style is None => style = Some(read(v))
          _ => raise @core.Invalid(usage)
        }
        i += 2
      }
      if i != flags.length() {
        raise @core.Invalid(usage)
      }
      let output = @recipe.detail_pack(
        load_recipe(file),
        book,
        policy.unwrap_or(default_detail(book)),
        level=level.unwrap_or("near"),
        style=style.unwrap_or(Json::empty_object()),
      )
      guard output.report is Object(full) &&
        full.get("cost") is Some(Object(cost)) else {
        raise @core.Invalid("missing detail report")
      }
      let (path, _) = write_pack(output.pack, dir, "", exclusive=true)
      let report = dir + "/report.json"
      save_new(report, output.report)
      let summary = cost.copy()
      summary["pack"] = Json::string(path)
      summary["report"] = Json::string(report)
      for
        key in [
          "requested", "level", "downgraded", "reason", "warnings", "unusedSources",
        ] {
        summary[key] = full[key]
      }
      for key in ["hidden", "changes", "protected", "hiddenEdits"] {
        if full[key] is Array(items) {
          summary[key] = Json::number(items.length().to_double())
        }
      }
      println(Json::object(summary).stringify(escape_slash=false))
    }
    _ => raise @core.Invalid(usage)
  }
}
