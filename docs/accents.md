# 草稿自动细化

在已有 `parts` 旁加 `"accents":true`。原来的点、摆位、挂件和颜色保留，工具在构建时另加接头和收边。省略开关或设为 `false` 保持原造型。给单件加 `"accents":false` 可只跳过这一件。

```json
{
  "accents":true,
  "parts":{
    "杆":{"path":[[0,0],[0,1]],"diameter":0.06,"color":"#475871"},
    "牌":{"outline":[[0.15,0.2],[0.95,0.2],[0.95,0.7],[0.15,0.7]],"depth":0.06}
  }
}
```

`杆·起接头`、`杆·末接头` 沿路径两端的切线朝内套入，大小跟随两端截面。`牌·收边` 沿拉伸末面的轮廓走一圈，也能跟随平滑轮廓、旋转和缩放。名字由原件名决定，与书写顺序无关。

## 只改一件

以下命令在空目录逐行运行，`forge` 指编译出的工具。第一行拿到的灯与“自由起形”用同一份草稿。加 `--draft` 暂时隐藏自动细节，去掉它即可在同一机位看差别。

```sh
forge search 自动细化 --out 灯.json
forge build 灯.json 原稿 --draft --preview
forge build 灯.json 细化 --compare 原稿
forge locate 灯.json --id 灯杆·末接头 --params '{"color":"#E99F52"}' --out 调色.json
forge locate 调色.json --id 灯杆 --params '{"width":0.07}' --out 加粗.json
forge build 加粗.json 改稿 --compare 细化
```

- **微调**　用 `locate` 改颜色等不改变占地的参数。单件修改保存在原有 `edits` 里。关闭时这些记录暂不参与构建，重新开启后仍生效。保留记录时用 `"accents":false` 明确关闭。
- **替换**　在 `parts` 中直接写同名部件，例如 `"灯杆·末接头":{"mount":"灯杆","at":1,"orient":"path","pitch":-90,"radius":0.055,"height":0.08}`。手写件优先，关闭自动细化仍保留。换型前检查对应 `edits` 是否还适用。
- **范围**　接头用于直接画的开放 `path` 配 `diameter` 或 `width`。跳过闭环、扁带、偏移线、借线和已挂接的笔画。收边用于直接拉伸的 `outline`，遇到折叠会尝试收窄，过小或仍放不下就跳过。需要避让相邻物件时请手工微调。导出为完整配方后，这些细节已是普通部件。继续调开关请保留原始草稿。
