///|
/// Application composition root shared by the CLI and SDK.
pub fn catalog() -> @f.Catalog raise {
  let book = @library.catalog()
  register_lamp(book)
  register_housing(book)
  register_trail(book)
  register_frontage(book)
  register_yard(book)
  register_case(book)
  register_survey(book)
  register_dial(book)
  register_stall(book)
  book
}

///|
/// Terms affect the short view only. User-authored tags are read from the
/// live catalog. A tag like 树 on a scatter rule describes an input, not an
/// action: only explicit placement words can propose a combination.
pub fn creator_terms() -> @recipe.SearchTerms {
  {
    aliases: {
      "树木": "树",
      "树枝": "枝条",
      "砖头": "砖",
      "地砖": "路面",
      "房子": "房屋",
      "小屋": "房屋",
      "瓦片": "瓦",
      "青瓦": "瓦",
      "黛瓦": "瓦",
      "白墙": "砌墙",
      "行李箱": "箱子",
      "围墙": "砌墙",
      "盖墙": "砌墙",
      "起稿": "白盒",
      "占位块": "占位",
      "占位盒": "占位",
      "调色": "配色",
      "替换": "换件",
      "森林": "林地",
      "树林": "林地",
      "林": "林地",
      "植物": "植被",
      "林子": "林地",
      "种树": "林地",
      "造林": "林地",
      "种一片": "林地",
      "种植": "林地",
      "墙": "砌墙",
      "砖墙": "砌墙",
      "墙面": "砌墙",
      "砌砖": "砌墙",
      "铺墙": "砌墙",
      "铺满": "铺地",
      "铺路": "铺地",
      "铺瓦": "屋顶",
      "按格": "遮罩",
      "围一圈": "环形",
      "排一圈": "环形",
      "摆一圈": "环形",
      "环形排列": "环形",
      "环排": "环形",
      "沿着路": "沿路",
      "沿线排列": "沿线",
      "沿路径排列": "沿线",
      "沿曲线排列": "沿线",
      "沿河": "河岸",
      "路灯": "灯具",
      "换色": "换材质",
      "改色": "换色",
      "换颜色": "换色",
      "换个颜色": "换色",
      "换画风": "画风",
      "秋天": "秋色",
      "起形": "白盒",
      "粗模": "白盒",
      "沿曲线": "曲线",
    },
    // Compiled tags include properties such as 种子 and 随机. Only
    // unambiguous object names can stand in for a compiled asset ID.
    // Assets authored in project files use their own names and tags.
    units: [
      "砖", "树", "瓦", "草", "草地", "岩石", "石头", "山石", "灯具",
      "航标", "房屋", "摊位", "箱子", "旋钮", "小院", "白盒", "木板",
      "柱", "球", "环", "棋子",
    ],
    placements: [
      "砌墙", "铺地", "铺瓦", "屋顶", "环形", "圆环", "林地", "散布",
      "成团", "等距", "按格", "遮罩", "沿路", "沿线", "沿街", "河岸",
      "临街",
    ],
    fillers: [
      "用", "把", "拿", "给", "帮我", "想要", "快速", "生成", "已有",
      "现成的", "这棵", "这块", "这个", "做", "建", "造", "成", "排",
      "摆", "种", "放", "砌", "变成", "变", "种成", "做成", "摆成",
      "排成", "一片", "一块", "一个", "一排", "一列", "一圈", "一面",
      "一棵", "一盏", "的", "、", "，",
    ],
  }
}

///|
/// Keep the decision about which registered components are general modelling
/// tools in the host project. Other components are reusable, editable objects.
pub fn creator_tools() -> Array[String] {
  [
    "forge/block@1", "forge/rounded-box@1", "forge/lathe@1.0.0", "forge/sweep@1",
    "forge/glazing@1", "forge/sweep-band@1", "forge/surface@1", "forge/terrain@1",
  ]
}

///|
/// These are ordinary searches, not a second registry. The overview skips
/// examples that the active project and installed generators cannot offer.
pub fn creator_topics() -> Map[String, Map[String, Array[String]]] {
  {
    "工具": {
      "从零起形": [
        "自由起形", "剪影", "弯线", "旋转剖面", "画曲面", "白盒",
      ],
      "快速铺开": [
        "砖 砌墙", "树 林地", "环排", "灯具 沿路", "瓦 铺瓦", "成组",
      ],
      "地图布局": [
        "大地图", "道路", "遮罩", "地形", "沿街", "成团",
      ],
      "粗模细化": [
        "提高完成度", "亮边", "贴合", "包边", "叠放", "双面", "暗缝",
        "太平", "太碎", "没特色", "改色", "换件",
      ],
    },
    "资产": {
      "建筑街道": [
        "小院", "商铺", "木桥", "路灯", "房屋", "摊位", "瓦", "双砖",
      ],
      "室内家具": [
        "咖啡馆", "桌子", "椅子", "灯具", "咖啡杯", "箱子", "餐椅",
      ],
      "自然植被": [
        "树", "草地", "岩石", "松树", "行道树", "松树 换色",
      ],
      "机械装饰": ["星盘", "旋钮", "黄铜", "卫星", "灯", "机械"],
    },
  }
}
