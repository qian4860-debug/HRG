# 41 · Virtuoso 里 pin 只显示 `ipin` 的原因与修复

2026-11-28。现象：在 `mypipe2217` 的 `SH_AMP` 原理图里，所有端口都显示成红色的 `ipin`，而原 LTC2217 工程显示 `AINP`、`AINN`、`CLK`、`EN`、`VREF`、`ADJ*`、`COMP_P/COMP_N` 等名字。

结论：**`ipin` 不是 pin 的名字，而是 pin 的 cell 名。** 你的 pin 实例的 `Pin Name`（`pin` 属性）为空，Virtuoso 就回退显示 cell 名 `ipin`；同时所有 pin 都是 input 类型，输出脚也没有改成 `opin`/`iopin`。

---

## 1. 先分清四个东西

| 名称 | 例子 | 作用 |
|---|---|---|
| cell 名 | `ipin`、`opin`、`iopin` | pin 的符号类型（输入/输出/双向） |
| 实例名 | `I0`、`I1` | 原理图里这个 pin 实例的名字 |
| **Pin Name** | `AINP`、`CLK`、`VREF` | **真正对外的端口名**，层次/网表/符号用它 |
| Net 名 | `net1`、`AINP` | 连线名，可以和 Pin Name 不同 |

你看到 `ipin`，说明第三项 `Pin Name` 是空的；不是“pin 被改名成 ipin”。

---

## 2. 为什么复制后会变成 `ipin`

常见原因：

1. **只复制了 schematic，没有复制/附着原 library 的 pin 符号**：原 `LTC2217_ALIB.ipin` 被替换成 `basic.ipin`，`pin` 属性丢失。
2. **复制时没有保留实例属性**：pin 的 `Pin Name` 没带过来。
3. **自己用 `basic.ipin` 放置 pin，但没有填 `Pin Name`**：默认显示 cell 名。
4. **所有 pin 都用了 `ipin`**：输出脚本应是 `opin`/`iopin`，方向也错了。
5. **显示设置问题**：极少数情况下 `Pin Name` 有值，但显示的是 instance name；用 `q` 看一下属性即可排除。

---

## 3. 单个 pin 的正确修法

1. 打开 `mypipe2217 SH_AMP` schematic。
2. 选中一个红色 `ipin`。
3. 按 `q`（Edit Properties）。
4. 在属性编辑器里找 **`Pin Name`**（有的版本叫 `pin`）：
   - 输入 `AINP`、`AINN`、`CLK`、`EN`、`VREF`、`ADJ1`…；
   - 不要只改 `Name`/`Instance Name`，那只改 `I0` 这类实例名。
5. 设置 **Direction**：
   - 输入：`input`（`ipin`）；
   - 输出：`output`（`opin`）；
   - 双向：`inputOutput`（`iopin`）。
6. 确认 `Net` 接在正确的线上。
7. `Check and Save`。

改完后，pin 应该显示 `AINP`，不再是 `ipin`。

---

## 4. 批量修法（推荐先备份）

### 方法 A：删掉重放（最稳）

1. 先记下原图每个 pin 的名字/方向/连接网。
2. 删除所有 `ipin`。
3. 用 `Create → Pin…` 重新放：
   - `Pin Name` 填名字；
   - `Direction` 选 input/output/inputOutput；
   - 放到对应 net 上。
4. 这样不会残留空属性。

### 方法 B：属性编辑器逐个改

适合 pin 不多（SH_AMP 约 20–30 个）：

- 选中 → `q` → 改 `Pin Name`/`Direction`；
- 改完一个用 `Tab`/下一个继续；
- 最后 `Check and Save`。

### 方法 C：SKILL 批量（先在小库试）

先备份，再在 CIW 里执行“查看”脚本，确认属性名：

```lisp
cv = geGetEditCellView()
foreach(inst cv~>instances
  when(member(inst~>cellName '("ipin" "opin" "iopin"))
    printf("inst=%s cell=%s net=%L pin=%L\n"
      inst~>name inst~>cellName inst~>net inst~>pin)
  )
)
```

看清楚 `pin` 属性是否为空、`net~>name` 是什么，再做映射。示例（按 net 名回填，先备份）：

```lisp
cv = geGetEditCellView()
foreach(inst cv~>instances
  when(member(inst~>cellName '("ipin" "opin" "iopin"))
    netObj = inst~>net
    when(netObj && netObj~>name != ""
      inst~>pin = netObj~>name
    )
  )
)
```

注意：

- 不同 Virtuoso 版本属性名可能是 `pin` 或 `pinName`，以 `q` 属性编辑器为准；
- `inst~>net` 在有些版本是 list，先 `printf` 确认；
- 不要直接在全库上跑，先在副本上跑。

---

## 5. 还要改 symbol view

只改 schematic 的 pin 不够。上层调用的 symbol 也要有同名 pin：

1. 打开 `mypipe2217 SH_AMP` 的 **symbol** view。
2. 选中 symbol 里的 pin，`q`，确认 `Pin Name`/方向与 schematic 一致。
3. 如果 symbol 里也是 `ipin`，用 `Create → Pin…` 重放，或改属性。
4. `Check → Hierarchy` / `Check and Save`，确认 schematic pin 与 symbol pin 一一对应。

否则会出现：

- 上层 symbol 的 pin 还是 `ipin`；
- 网表/层次检查报 pin 不匹配；
- 仿真激励接不上。

---

## 6. 方向：不是所有 pin 都是 `ipin`

原 LTC2217 的 pin 有输入/输出/双向：

| 类型 | 符号 | 例子 |
|---|---|---|
| 输入 | `ipin` | `AINP`、`AINN`、`CLK`、`EN`、`VREF`、`ADJ*` |
| 输出 | `opin` | `COMP_P`、`COMP_N`、`VL_P`、`VL_N`、`VOP`、`VON` |
| 双向/电源 | `iopin` | 某些参考/测试脚 |

如果你把所有脚都放成 `ipin`：

- 输出脚被当成输入，层次检查/网表方向错；
- 上层 symbol 可能连不上；
- 仿真源/负载方向不对。

修法：输出脚用 `opin`，双向/电源用 `iopin`；不要只改名字不改 cell 类型。

---

## 7. 检查清单

- [ ] 每个 pin 的 `Pin Name` 非空；
- [ ] 每个 pin 的 `Direction` 正确；
- [ ] 每个 pin 接在正确 net；
- [ ] symbol view 的 pin 与 schematic 一致；
- [ ] `Check and Save` 无错；
- [ ] `Check → Hierarchy` 无 pin mismatch；
- [ ] 上层 symbol 不再显示 `ipin`；
- [ ] 网表里端口名正确。

---

## 8. 一句话

**`ipin` 是 cell 名，不是端口名；选中 pin 按 `q`，把 `Pin Name` 填成 `AINP` 等，把 `Direction` 改成 input/output/inputOutput，再同步修改 symbol view。** 批量改先备份，用 `q` 确认属性名，再用 SKILL 回填；不要只改实例名，也不要把输出脚留在 `ipin`。
