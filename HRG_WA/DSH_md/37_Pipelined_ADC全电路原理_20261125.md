# 37 · `Pipelined_ADC` 全电路原理

2026-11-25。对象是 `techrevzwb/pipeline/Pipelined_ADC`：

- `ADC_TOP`：SHA + 6 个 1.5 位流水级 + 末级 2 位 Flash + IBIAS；
- `SHA_1`：输入采样保持；
- `Bootstrapped_switch`：自举采样开关；
- `STAGE_1to6`：1.5 位/级流水级；
- `sub_ADC`：1.5 位子 ADC；
- `sub_DAC`：3 电平 DAC；
- `OTA_high_gain`：残差放大器；
- `SC_CMFB`：开关电容共模反馈；
- `Flash_ADC`：末级 2 位 flash；
- `comparator`：StrongArm 动态比较器；
- `IBIAS`：偏置电流镜。

读图边界：截图能看清器件名、部分 W/L、m 和电容值；`sch.oa` 是二进制，不能像网表一样逐线核对。下面按“从图上看/推断”讲原理。

---

## 1. 总体：6 级 1.5 位 + 末级 2 位 Flash

`ADC_TOP` 的信号链：

```text
VINP/VINN
   │
   ▼
┌──────────────┐
│   SHA_1      │  采样保持：bootstrap + OTA + SC_CMFB
└──────┬───────┘
       │ OUTP/OUTN
       ▼
┌──────────┐   ┌──────────┐   ┌──────────┐   ┌──────────┐   ┌──────────┐   ┌──────────┐
│ STAGE 1  │──▶│ STAGE 2  │──▶│ STAGE 3  │──▶│ STAGE 4  │──▶│ STAGE 5  │──▶│ STAGE 6  │
│ 1.5b     │   │ 1.5b     │   │ 1.5b     │   │ 1.5b     │   │ 1.5b     │   │ 1.5b     │
└────┬─────┘   └────┬─────┘   └────┬─────┘   └────┬─────┘   └────┬─────┘   └────┬─────┘
     │ D0/D1        │              │              │              │              │
     └──────────────┴──────────────┴──────────────┴──────────────┴──────────────┘
                                      │
                                      ▼
                              ┌──────────────┐
                              │  Flash_ADC   │  末级 2 位
                              │  3 comparators│
                              └──────┬───────┘
                                     │ D0/D1
                                     ▼
                              数字校正（片外/测试台）
                              6×1 + 2 ≈ 8 位

参考/偏置：
VREFP/VREFN/VCM → 所有 stage / Flash
IBIAS → IBN<1:8> → 各 OTA/比较器偏置
时钟：
CLKS/CLKH（主采样/保持）
CLKSA/CLKHA（提前/辅助采样/保持，底板开关）
```

### 1.1 分辨率

- 6 个 1.5 位级，每级贡献 1 个有效位 → 6 位；
- 末级 `Flash_ADC` 输出 2 位；
- 合计约 **8 位**。

每个 1.5 位级还输出 2 位原始码（D0/D1），6 级 + 末级 2 位共 14 条原始判决；数字端按 1 位重叠做校正，得到 8 位。

### 1.2 采样率

- 测试台 `fs=100M`；
- 1 Vpp 输入，1.8 V 电源，VCM 约 0.9 V；
- 512 点 FFT，输入约 6.93 MHz；
- `OTA_high_gain` 标注 Gain=74 dB、GBW=800 MHz、PM=60°、1.2 mA。

---

## 2. `SHA_1`：输入采样保持

### 2.1 从图上看

- 13 个实例、18 个 net、12 个 pin；
- 两个 `Bootstrapped_switch`（上/下）；
- 采样电容/反馈电容；
- `OTA_high_gain`（三角形）；
- `SC_CMFB`；
- 输出开关；
- 时钟 `CLKS/CLKH/CLKSA/CLKHA`，`VCM`、`VREFP/VREFN`。

### 2.2 拓扑

这是一个**翻转式采样保持放大器（flip-around SHA）**：

```text
采样相位（CLKS）：
VINP/VINN ──[bootstrap 开关]── C_s ── VCM
OTA 复位/单位增益，SC_CMFB 建立

保持相位（CLKH）：
C_s 下极板切换到 OTA 输出/反馈节点
OTA 保持虚拟地，输出 OUTP/OUTN
```

- `Bootstrapped_switch` 保证 \(R_{on}\) 恒定；
- `C_s` 采样输入；
- `OTA_high_gain` 作为缓冲/放大器；
- `SC_CMFB` 稳住输出共模；
- `CLKSA/CLKHA` 是提前的辅助时钟，先断开底板开关，降低电荷注入；
- 输出 `OUTP/OUTN` 送第一级。

### 2.3 为什么用 SHA

- 第一级 1.5 位 sub_ADC 和 DAC 会对输入产生回踢；
- SHA 隔离回踢，保证采样时刻一致；
- 自举开关 + 底板采样保证 8 位/100 MS/s 的线性度；
- OTA 74 dB 增益足够 8 位（不需要 14 位那种 100 dB+）。

---

## 3. `Bootstrapped_switch`：自举采样开关

### 3.1 从图上看

- 13 个实例、11 个 net、5 个 pin；
- 器件：`PM1..PM4`（p18）、`NM0..NM7`（n18）、`C0=600 fF`；
- 输入 `VIN`、`CLKS/CLKSB`；
- 输出 `VOUT`；
- 右侧虚线框 `switch` 是主开关。

### 3.2 原理

```text
预充相位（CLKS 低）：
VDD ──[PM1/PM2]── C0 ── VSS
C0 充电到 VDD

采样相位（CLKS 高）：
C0 下极板接到 VIN
C0 上极板通过 PM3/PM4/NM0/NM1 堆叠
主开关栅极 = VIN + VDD
```

- `PM1/PM2`：预充开关；
- `NM0/NM1`：把 C0 下极板接到 VIN；
- `PM3/PM4`：栅极抬升/钳位；
- `NM2/NM3`：主开关栅极驱动；
- `NM4/NM5`：主开关；
- `NM6/NM7`：dummy/保护；
- `CLKSB` 是反相时钟，保证预充和堆叠不重叠。

自举后：

\[
V_{GS}\approx V_{DD}
\]

\(R_{on}\) 近似恒定，输入大信号时不会因 \(V_{GS}\) 下降而变慢/失真。

### 3.3 为什么 600 fF

- C0 要远大于主开关栅极电容，才能把栅极抬到 \(V_{IN}+V_{DD}\)；
- 600 fF 是驱动能力/面积/寄生之间的折中；
- C0 太小，栅极抬升不足，\(R_{on}\) 变大；太大，预充/面积/时钟负载变大。

---

## 4. `STAGE_1to6`：1.5 位流水级

### 4.1 从图上看

- 21 个实例、27 个 net、16 个 pin；
- 输入 `INP/INN`，输出 `OUTP/OUTN`；
- `sub_ADC`、`sub_DAC`、`OTA_high_gain`、`SC_CMFB`；
- 多个 `Bootstrapped_switch`/开关；
- 时钟 `CLKS/CLKH/CLKSA/CLKHA`；
- 数字输出 `D0/D1`；
- 参考 `VREFP/VREFN/VCM`。

### 4.2 1.5 位传递

1. **采样**：输入采到采样电容。
2. **sub_ADC**：两个比较器，阈值 \(\pm V_{ref}/4\)，输出 \(D=-1/0/+1\)。
3. **sub_DAC**：根据 D 把电容底极板接到 VREFP/VCM/VREFN，减去 \(D V_{ref}/2\)。
4. **OTA**：闭环增益 2，输出：

\[
V_{res}=2(V_{in}-D V_{ref}/2)=2V_{in}-D V_{ref}
\]

5. **下一级**：下一级在相反相位采样 \(V_{res}\)。
6. **数字输出**：D0/D1 送数字校正。

### 4.3 1.5 位真值表

| 输入范围 | D | 残差 |
|---|---|---|
| \(V_{in}>+V_{ref}/4\) | \(+1\) | \(2V_{in}-V_{ref}\) |
| \(-V_{ref}/4\le V_{in}\le +V_{ref}/4\) | \(0\) | \(2V_{in}\) |
| \(V_{in}<-V_{ref}/4\) | \(-1\) | \(2V_{in}+V_{ref}\) |

残差始终在 \(\pm V_{ref}/2\) 内，下一级 1.5 位 sub_ADC 可以继续量化。

### 4.4 级间时序

```text
CLKS：本级采样
CLKH：本级保持/放大，下一级采样
CLKSA：提前采样/底板开关
CLKHA：提前保持/底板开关
```

- `CLKSA` 比 `CLKS` 提前，先断开底板开关；
- `CLKHA` 比 `CLKH` 提前，保证电荷转移顺序；
- 6 级流水线填满后，每个时钟输出一个样本；
- 延迟约 6 个时钟（100 MS/s → 60 ns）。

---

## 5. `sub_ADC`：1.5 位子 ADC

### 5.1 从图上看

- 24 个实例、25 个 net、12 个 pin；
- 电阻串从 `VREFP` 到 `VREFN`，抽头 3/4、2/4、1/4；
- 两个 `comparator`；
- 开关电容输入网络（`VIN/VIP/VCM`）；
- 时钟 `CLKS/CLKH/CLKC`；
- 数字输出 `d0/d1`；
- 注释：

```text
3/4 - 2/4 = 1/4
1/4 - 2/4 = -1/4
```

### 5.2 原理

- `VCM = 2/4 VREF`；
- 两个阈值：

\[
V_{TH+}=V_{CM}+V_{ref}/4=3/4V_{ref}
\]

\[
V_{TH-}=V_{CM}-V_{ref}/4=1/4V_{ref}
\]

- 比较器 1：\(V_{in}>V_{TH+}\)？
- 比较器 2：\(V_{in}>V_{TH-}\)？
- 两个比较器输出经 NAND/NOR 编码成 `d0/d1`（3 个合法码）。
- 开关电容输入网络在 `CLKS` 采样、`CLKH` 比较，降低回踢/失调。
- `CLKC` 是比较器时钟。

### 5.3 为什么用电阻串

- 1.5 位只需要 2 个阈值，电阻串简单、单调；
- 3/4、2/4、1/4 抽头由参考缓冲驱动；
- 比较器失调由 1.5 位冗余容忍（阈值离 0 远）；
- 电阻串的匹配/噪声影响阈值精度，但 8 位系统要求不高。

---

## 6. `sub_DAC`：3 电平 DAC

### 6.1 从图上看

- 16 个实例、19 个 net、9 个 pin；
- 输入 `d0/d1`；
- NAND/NOR 门译码；
- 开关阵列接到 `VREFP/VCM/VREFN`；
- 时钟 `CLKH/CLKH_b/CLKHD`；
- 输出到采样电容底极板。

### 6.2 原理

`d0/d1` 译码成 3 个状态：

```text
D = -1 → 底极板接 VREFN
D =  0 → 底极板接 VCM
D = +1 → 底极板接 VREFP
```

- 采样相位：电容采输入；
- 保持相位：底极板按 D 切换，电容上形成 \(V_{in}-D V_{ref}/2\)；
- OTA 闭环，把残差放大 2 倍；
- `CLKHD` 是 dummy/提前时钟，匹配开关电荷注入；
- NAND/NOR 保证 3 个状态互斥，避免同时接通参考。

### 6.3 为什么用 3 电平

- 1.5 位只有 3 个码；
- 3 电平 DAC 简单、线性；
- 比二进制 DAC 少开关/电容；
- 冗余大，比较器/OTA 误差容忍度高。

---

## 7. `OTA_high_gain`：残差放大器

### 7.1 从图上看

- 31 个实例、27 个 net、10 个 pin；
- 左侧 `BIAS`：电流镜，产生 `vp1/vp2/vn1/vn2`；
- 中间 `CMFB`：共模反馈，产生 `vcmfb`；
- 右侧主 OTA：PMOS 电流源、NMOS 输入对、cascode、输出级；
- 标注：

```text
Gain = 74 dB
GBW = 800 MHz
PM = 60 deg
1.2 m（偏置电流，约 1.2 mA）
```

### 7.2 拓扑

```text
VINP/VINN
   │
   ▼
NMOS 输入对
   │
   ▼
PMOS cascode 负载（第一级）
   │
   ▼
class-AB/推挽输出级（第二级）
   │
   ▼
VOUTP/VOUTN
```

- 第一级：高增益、低噪声；
- 第二级：大摆幅/驱动；
- `CMFB`：稳住输出共模；
- `BIAS`：给两级提供偏置；
- 1.2 mA 偏置，74 dB 增益，800 MHz GBW，60° 相位裕度。

### 7.3 为什么 74 dB 够

- 系统约 8 位，1 个 LSB 约 \(1/256\)；
- 有限增益误差约 \(1/A_v\)；
- 74 dB ≈ 5000，远大于 256，余量足够；
- 800 MHz GBW 保证 100 MS/s 下残差建立；
- 60° PM 保证闭环稳定。

### 7.4 与 LTC2217 的对比

- LTC2217 16 位需要 >100 dB 增益、400 MHz S/H；
- 本项目 8 位只需要 74 dB、800 MHz GBW；
- 所以 OTA 可以更简单、更低功耗；
- 但 1.2 mA/级 × 6 级 + SHA，功耗仍不小。

---

## 8. `SC_CMFB`：开关电容共模反馈

### 8.1 从图上看

- 10 个实例、12 个 net、9 个 pin；
- 四个传输门 `switch_comp_foe_SC_CMFB`；
- 四个 MIM 电容：

```text
C2/C3/C4/C? ≈ 47.481 fF
```

- 输入 `VOUTP/VOUTN`、`VCM`；
- 时钟 `CLKS/CLKH`；
- 输出 `VBIAS`；
- 电源 `VDD/VSS`。

### 8.2 原理

这是一个**开关电容共模检测/反馈网络**：

```text
CLKS：把 VOUTP/VOUTN 的共模采样到电容
CLKH：与 VCM 比较/电荷共享
输出 VBIAS → OTA 共模控制
```

- 四个 47.481 fF 电容两两采样输出/参考；
- 传输门按 `CLKS/CLKH` 非交叠切换；
- 电荷再分配后，`VBIAS` 反映共模误差；
- `VBIAS` 送 OTA 的 CMFB 端，调输出共模；
- 没有独立误差放大器，属于**无源/电荷共享型 SC CMFB**，简单、低功耗。

### 8.3 为什么用开关电容

- 不连续加载 OTA 输出；
- 采样保持后比较，降低 offset；
- 时钟控制检测时刻，避开输出瞬态；
- 47.481 fF 小电容，面积小；
- 代价是电荷注入/时钟馈通，需要对称版图。

---

## 9. `Flash_ADC`：末级 2 位 Flash

### 9.1 从图上看

- 42 个实例、38 个 net、11 个 pin；
- 电阻串 `VREFP→VREFN`，抽头 3/4、2/4、1/4；
- 三个 `comparator`；
- 开关电容输入网络；
- 数字 NAND/NOR 编码；
- 输出 `D0/D1`；
- 注释：

```text
3/4 - 1/4 = 1/2
2/4 - 2/4 = 0
1/4 - 3/4 = -1/2
```

### 9.2 原理

- 3 个比较器把输入与 1/4、2/4、3/4 比较；
- 温度计码经 NAND/NOR 编码成 2 位；
- 这是末级 2 位 flash，不再产生残差；
- 输入来自第 6 级残差；
- 时钟 `CLKS/CLKH` 控制采样/比较；
- 比较器是 StrongArm（见下）。

### 9.3 为什么末级用 flash

- 最后 2 位不需要再放大；
- 3 个比较器即可，速度快；
- 不需要 OTA，降低功耗；
- 与 6 个 1.5 位级组合，得到 8 位。

---

## 10. `comparator`：StrongArm 动态比较器

### 10.1 从图上看

- 23 个实例、16 个 net、7 个 pin；
- 输入 `VINP/VINN`；
- 时钟 `CLKC`；
- 输出 `OUTP/OUTN`；
- PMOS/NMOS 交叉耦合对、预充开关、尾电流开关；
- 图中标注 `StrongArm Comparator`。

### 10.2 原理

```text
预充相位（CLKC 低）：
输出节点预充到 VDD
尾电流关断

求值相位（CLKC 高）：
尾电流导通
输入对把差分电压转成电流
交叉耦合对正反馈再生
输出迅速到 VDD/VSS
```

- 预充：`OUTP/OUTN` 复位；
- 求值：输入对 + 交叉耦合正反馈；
- 再生时间：

\[
t_{reg}\approx \tau_{reg}\ln\frac{V_{DD}}{\Delta V_0}
\]

- 输入差越小，再生越慢；近零输入可能亚稳态；
- 用于 sub_ADC/Flash，时钟 `CLKC`；
- 8 位系统对比较器噪声/失调要求不高，1.5 位冗余容忍。

---

## 11. `IBIAS`：偏置电流镜

### 11.1 从图上看

- 48 个实例、49 个 net、5 个 pin；
- 输入 `IBN1/IBN2`（参考电流）；
- 输出 `IBN<1:8>`；
- 长串 PMOS/NMOS 电流镜；
- 左右对称/多路复制。

### 11.2 原理

```text
IBN1/IBN2 → 参考电流 → PMOS/NMOS 电流镜
                         ├── IBN<1> → SHA/OTA
                         ├── IBN<2> → STAGE1
                         ├── ...
                         └── IBN<8> → Flash/比较器
```

- `IBN1/IBN2` 是外部/内部参考电流；
- 电流镜按比例复制到 8 路；
- 每路给一个 OTA/比较器/SC_CMFB；
- 长串布局保证匹配；
- 偏置噪声/失配会影响 OTA gm/带宽，需要去耦/对称。

### 11.3 为什么需要 8 路

- 6 个 stage + SHA + Flash/CMFB，至少 8 路；
- 每路独立偏置，避免级间串扰；
- 匹配布局，保证各级 OTA 工作点一致。

---

## 12. 全链路时序与数字校正

### 12.1 采样/保持

```text
CLKS 高：SHA 采样 VINP/VINN
CLKH 高：SHA 保持，输出 OUTP/OUTN
CLKSA/CLKHA：提前的底板开关时钟
```

### 12.2 流水线

```text
Stage1 采样 SHA 输出
Stage1 保持/放大 → Stage2 采样
Stage2 保持/放大 → Stage3 采样
...
Stage6 保持/放大 → Flash 采样
Flash 输出 2 位
```

- 6 级 + Flash，延迟约 6–7 个时钟；
- 每个 stage 输出 2 位原始码 D0/D1；
- 数字校正按 1 位重叠对齐；
- 6×1.5b + 2b ≈ 8b。

### 12.3 数字校正

- 每级 1.5 位码 \(D_i\in\{-1,0,+1\}\)；
- 数字端按权重相加：

\[
D_{out}=\sum_{i=1}^{6}D_i2^{7-i}+D_{7}
\]

- 1 位重叠容忍比较器失调/OTA 建立误差；
- 顶层只引出 D0/D1，数字校正可在片外/测试台完成；
- 若片内没有 `Digital_correction` 实例，8 位输出由外部脚本/FPGA 合成。

---

## 13. 关键数字

| 量 | 值 | 说明 |
|---|---:|---|
| 级数 | 6 × 1.5b + 2b Flash | 约 8 位 |
| 采样率 | 100 MS/s | 测试台 `fs=100M` |
| 输入 | 1 Vpp | 输入共模约 0.5 V（测试台 `vin_dc`）；1.8 V 电源 |
| 每级增益 | 2 | 1.5b 级 |
| 阈值 | \(\pm V_{ref}/4\) | sub_ADC |
| OTA 增益 | 74 dB | `OTA_high_gain` |
| OTA GBW | 800 MHz | 标注 |
| OTA PM | 60° | 标注 |
| OTA 偏置 | ~1.2 mA | 标注 `1.2m` |
| 自举电容 | 600 fF | `C0` |
| SC_CMFB 电容 | 47.481 fF | 4 个 |
| 比较器 | StrongArm | sub_ADC/Flash |
| 延迟 | ~6–7 时钟 | 100 MS/s → 60–70 ns |

---

## 14. 设计要点

1. **1.5 位/级**：阈值 \(\pm V_{ref}/4\)，3 电平 DAC，冗余大，比较器/OTA 要求低。
2. **自举开关**：600 fF 自举电容，保持 \(R_{on}\) 恒定，8 位/100 MS/s 线性度的基础。
3. **翻转式 SHA**：采样电容 + OTA + SC_CMFB，隔离第一级回踢。
4. **OTA 74 dB/800 MHz**：8 位不需要 100 dB+，但 100 MS/s 需要高 GBW。
5. **SC_CMFB**：4 个 47.481 fF 电容 + 传输门，无源电荷共享，简单低功耗。
6. **StrongArm 比较器**：动态预充/再生，速度快、功耗低；近零输入有亚稳态。
7. **6 级 + Flash**：6 个 1.5b 级 + 2b flash ≈ 8b；数字校正按 1 位重叠。
8. **IBIAS 8 路**：每级独立偏置，匹配布局，避免级间串扰。

---

## 15. 文件地图

```text
techrevzwb/pipeline/Pipelined_ADC/
├─ ADC_TOP/                 顶层：SHA + 6 stages + Flash + IBIAS
├─ SHA_1/                   输入采样保持：bootstrap + OTA + SC_CMFB
├─ Bootstrapped_switch/     自举开关：C0=600fF
├─ STAGE_1to6/              1.5 位流水级：sub_ADC + sub_DAC + OTA + SC_CMFB
├─ sub_ADC/                 1.5 位子 ADC：2 comparators + 电阻串
├─ sub_DAC/                 3 电平 DAC
├─ OTA_high_gain/           残差放大器：74dB/800MHz/60°/1.2mA
├─ SC_CMFB/                 开关电容共模反馈：4×47.481fF
├─ Flash_ADC/               末级 2 位 flash：3 comparators
├─ comparator/              StrongArm 动态比较器
├─ IBIAS/                   8 路偏置电流镜
└─ Testbench_ADC_TOP/       fs=100M, 1Vpp, 512 点 FFT
```

截图中的 W/L、m、R、C 值只用于说明量级；正式设计以 Virtuoso 原图、PEX 和仿真为准。
