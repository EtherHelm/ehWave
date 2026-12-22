# KCS 静水航行双向耦合算例

[English](README.md)

## 上游算例

本示例改自 Jarle Vinje Kramer 的 `numerical_towing_tank_validation` 仓库，原工况为 Fr = 0.2599 的 KCS 静水阻力。示例沿用上游的船体几何、开尔文尾流加密区几何和刚体运动设置，允许船体升沉和纵摇。[上游 KCS 算例（提交 `2fef04b`）][upstream]

## 相比上游的改动

| 设置 | 本示例 |
| --- | --- |
| 求解器和航速 | 使用 OpenFOAM v2512 的 `interFoam`。弗劳德数设为 0.26，CFD 来流沿 x 轴正向，速度为 2.19701 m/s。 |
| CFD 计算域和网格 | 半域缩小至 x ∈ [−6, 6] m、y ∈ [0, 3] m，y = 0 为对称面。背景网格改为 48 × 12 × 44，降低船体附近的加密级别，船体棱柱层由 6 层减至 4 层。随算例提供的网格有 234,946 个单元。 |
| HOS 初始化 | 随算例提供的静水文件采用 256 × 256 周期网格，Δx = Δy = 0.16 m，水深为 2000 m。 |
| 双向耦合和参考系 | ehWave 将 CFD 自由液面（`alpha.water = 0.5`）关于 y = 0 镜像后回传给 HOS。CFD 使用随船坐标系，HOS 使用大地坐标系，参考系转换速度设为 `(-2.19701 0 0)` m/s。 |
| 松弛区 | 用 ehWave 的 `ehEOM` 替换上游的垂向速度阻尼，使 CFD 的速度和水相体积分数向 HOS 解松弛。三处松弛区分别为 x ∈ [−6, −5.75] m、x ∈ [5.75, 6] m 和 y ∈ [2.75, 3] m，各宽 0.25 m。 |
| 时间步和输出 | 从 0 s 算到 40 s，每 5 s 保存一次。初始时间步为 0.0025 s。OpenFOAM 按 `maxCo = 2` 和 `maxAlphaCo = 1` 自适应调整时间步，最大时间步为 0.01 s。 |

## ehWave 配置

### HOS 波浪模型

[`constant/ehWaveProperties`](constant/ehWaveProperties) 中的 `wave1` 选择 HOS 波浪模型并设置参考系。

```foam
wave1
{
    waveType        GPLWave;
    filePath        "constant/calm_water_256.bin";
    ipcUrl          "abstract://ehWave-KCS-Fr026-x6-y3-hos256-example";
    serverPath      "./tools/runGPLServer";
    logPath         "log.hos";
    frameVelocity   ( -2.19701 0 0 );
    waterLevel      0;
    mirrorY         true;
}
```

- `GPLWave` 与 GPLServer 交换波场数据。`serverPath` 指定启动程序，`ipcUrl` 指定本地通信地址，`logPath` 指定日志文件。`run.sh` 每次启动时都会设置独立的通信地址。
- `filePath` 指向随算例提供的 [HOS 静水初始文件](constant/calm_water_256.bin)，从 0 s 启动时直接读取。文件采用 256 × 256 周期网格，两个水平方向的间距均为 0.16 m，水深为 2000 m。
- `frameVelocity` 是船在大地坐标系下的速度。在时刻 `t`，ehWave 通过 `x_HOS = x_CFD - 2.19701*t` 转换 x 坐标，并将 HOS 流速换算回随船坐标系。`waterLevel 0` 表示静水面在 `z = 0`。`mirrorY true` 将 CFD 波面点关于 `y = 0` 镜像后一并送给 HOS。

### HOS 向 CFD 提供目标波场

`inlet` 和 `outlet` 的速度 [`0/U`](0/U) 使用 `ehWaveVel`，压力 [`0/p_rgh`](0/p_rgh) 使用 `fixedFluxPressure`，水相体积分数 [`0/alpha.water`](0/alpha.water) 使用 `ehWaveAlpha`。两种波场边界均引用 `waveName wave1`。网格将上游端面、外侧面和底面并入 `inlet`，没有独立的 `ground` patch。[`constant/fvOptions`](constant/fvOptions) 在 CFD 域内定义松弛区。

```foam
waveRelaxation
{
    type                  ehEOM;
    active                on;
    selectionMode         all;
    zones
    (
        { direction (1 0 0);  width 0.25; origin (-6 0 0); }
        { direction (-1 0 0); width 0.25; origin (6 0 0); }
        { direction (0 -1 0); width 0.25; origin (0 3 0); }
    );
    waveName              wave1;
    characteristicFreq    4.465;
    coeffVel              0.5;
    alphaRelax            true;
    coeffAlpha            0.1;
}
```

每个松弛区从 `origin` 出发，沿 `direction` 向域内延伸 `width` 米。源项遍历全部网格单元，余弦权重从各松弛区外缘的 1 逐渐降到内缘的 0。`ehEOM` 将水相流速向 HOS 流速松弛。`alphaRelax true` 同时将 `alpha.water` 向 HOS 波面下方的 1 和上方的 0 松弛。`characteristicFreq`（4.465 rad/s）设定松弛速率的尺度，速度和水相体积分数的倍率分别是 `coeffVel = 0.5` 和 `coeffAlpha = 0.1`。

### CFD 向 HOS 回传自由液面

[`system/controlDict`](system/controlDict) 加载 `../../bin/libehWave.so`，并在 `functions` 中启用以下功能对象。

```foam
ehTwoWayCoupling
{
    type            ehTwoWayCoupling;
    enabled         true;
    waveName        wave1;
}
```

该功能对象使用 OpenFOAM 的 `isoSurfaceTopo` 提取 CFD 的 `alpha.water = 0.5` 等值面上的点，并通过 `wave1` 回传给 HOS。同一字典中的 `waveSurface` 功能对象在每个保存时刻另行输出 VTK 波面，用于查看结果。

## 运行方法

在 OpenFOAM v2512 环境中，从本目录执行 `./run.sh`。脚本使用 `0/` 中的 CFD 初始场和 `constant/polyMesh/` 中的网格，并通过 `constant/calm_water_256.bin` 初始化 HOS，默认使用 8 个 MPI 进程。计算结束后，脚本重建各保存时刻的 CFD 场，并把对应的 HOS 状态复制到同一时间目录。

运行前需编译 ehWave，生成 `../../bin/libehWave.so`。仓库已提供 Linux x86-64 版原版 HOS 服务程序 [`../../bin/GPLServer`](../../bin/GPLServer)。

运行日志为 `log.interFoam` 和 `log.hos`，CFD 自由液面输出位于 `postProcessing/waveSurface/`。

## 40 s 自由液面对比

下图对比同一算例在 40 s 时的 HOS 全域势流波面与 OpenFOAM 黏流自由液面（`alpha.water = 0.5`）。两图均采用随船坐标，并共用相对于静水面的高程色标。灰色表示未采样到 CFD 等值面的位置，深色轮廓表示船体与静水面的交线。

![KCS 算例 40 s 自由液面：HOS 全域势流波面与 OpenFOAM 黏流波面](figures/free_surfaces_t40.png)

[upstream]: https://github.com/jarlekramer/numerical_towing_tank_validation/tree/2fef04b4152478b58679cc1e623ab1e1c414a525/calm%20water%20resistance/KCS/Fr0.2599
