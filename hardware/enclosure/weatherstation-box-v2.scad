// 天气站电池版壳体 v4（第二版；基于 v3/weatherstation-box.scad 复制修改）
// 结构：底板 + 四壁 + 盖板；载板**挂在盖板下方**的 4 根柱子上（开盖即见电池），
//       电池和充电/升压模块都装在内腔底部，深仓不占载板面积。
//
// 本文件是 v4 第二版，与 v3 的差异见本文件头部注释；v3 保存在 weatherstation-box.scad。
//
// 重新生成：
//   openscad -o base-v2.stl  --export-format binstl -D part=\"base\"  weatherstation-box-v2.scad
//   openscad -o lid-v2.stl   --export-format binstl -D part=\"lid\"   weatherstation-box-v2.scad
//   xvfb-run -a openscad -o preview-v2.png --imgsize=1600,1100 --viewall weatherstation-box-v2.scad
//
// 单位 mm。坐标：x 向右、y 向里、z 向上；y=0 是正面（USB-C 那一面）。

/* ---------- 参数 ---------- */
wall      = 2.4;    // 侧壁厚
floor_th  = 2.4;    // 底板厚
lid_th    = 3.0;    // 盖板厚
corner_r  = 6;      // 外形圆角（R4 时四角 Φ5.4 沉台只剩 0.11 mm 刀刃，嘉立创按壁薄拒单）

cav_w     = 90;     // 内腔宽（x）
cav_d     = 72;     // 内腔深（y）；v2 由 68 加高到 72，容纳 PMS5003
cav_h     = 47.5;   // 内腔高（z，从底板内侧算）；v2 由 48 微调到 47.5，使 base 最小边 49.9<50 进嘉立创免费档

pcb_w     = 80;
pcb_d     = 60;
pcb_x0    = 5;
pcb_y0    = 4;
pcb_th    = 1.6;   // 载板厚度
pcb_z     = 27;     // 载板底面距底板内侧
hole_inset = 3.5;   // 载板安装孔距板边

bat_l     = 78.0;   // 电池座（单节 18650 + 带簧片电池座 78 × 22 × 21）
bat_w     = 22.0;
bat_h     = 21.0;
bat_y0    = 7;      // 电池座起始 y（v1 立放后在最下面）
bat_ys0   = 42;     // v2：电池座贴背板，y 起点在 PMS 上方；留 4mm 走线缝（PMS 占 y 0..38，间隙 38..42 给 8P 排线）

pms_l     = 50;     // PMS5003 本体长（沿 x）
pms_w     = 38;     // 宽（沿 y = 厚度，进出风面朝 -y 时占 38 mm 从底板往上）
pms_h     = 21;     // 厚（沿 z，进出风面是 50×21 长边面）
pms_x0    = 20;     // x 起始（居中 20..70，避开载板支柱 @x8.5/81.5 与四角柱 2.6/87.4）
pms_y0    = 0;      // v2 新方案：PMS 进出风面贴底板（y=0），不再是贴后壁

mod_l     = 29.3;   // TP4056 模块
mod_w     = 17.5;
mod_lift  = 6;      // 垫台高度
mod_x0    = 5;      // 模块在载板前侧的位置（Type-C 朝 -x）
mod_y0    = 12;     // 立放后离底面 12 mm（避开盖板载板柱 Φ6 @(8.5,7.5)）

usbc_w    = 10;     // USB-C 开口（开在左壁，模块 Type-C 朝 -x）
usbc_h    = 4.2;
usbc_z    = floor_th + pcb_z + pcb_th + 2.8;  // Type-C 口中心（模块贴载板顶面，无垫台）：≈33.8
vent_x0   = 42;     // 前壁传感器进风槽起始 x
vent_n    = 5;      // 盖板通风槽数（v2 由 6+3 减为 5，对齐 AHT20/BMP280 x 50–80）
vent_nl   = 0;      // v2 不再用左侧追加槽（保留参数兼容位）
vent_pitch= 5.2;    // 槽间距
vent_w    = 3.0;    // 槽宽
vent_z0   = 29;     // 槽底（载板顶面 28.6 之上）
vent_h    = 14;     // 槽高

screw_pilot = 1.7;  // M2.5 自攻底孔
screw_hole  = 2.8;  // 通孔
corner_boss = 5.4;  // 四角立柱直径（与内壁重叠，避免共面）
rail_w      = 6.0;   // 底部垫高棱宽度（foot_style="rails" 时）

foot_style  = "pads"; // "pads" = 4 个圆角支撑脚；"rails" = 2 条圆角长棱
foot_w      = 10.0;   // 脚着地宽（x）
foot_d      = 12.0;   // 脚着地长（z）
foot_tw     = 6.0;    // 脚贴箱底宽（x）：上窄下宽，侧面往上收，打印不外悬
foot_td     = 8.0;    // 脚贴箱底长（z）
foot_h      = 5.0;    // 脚高（-y，垫高 5 mm）
foot_r      = 1.2;    // 着地四角圆角；着地平面 ≈ 10×12 圆角矩形
foot_inset  = 6.0;    // 脚离外缘
pillar_d    = 6.0;  // 盖板下方载板支柱直径

/* ---------- 派生 ---------- */
outer_w = cav_w + 2*wall;      // 94.8
outer_d = cav_d + 2*wall;      // 72.8
outer_h = floor_th + cav_h + lid_th;  // 53.4
part = "all";   // base | lid | bag | all

eps = 0.01;
emb = 0.2;

/* ---------- 工具 ---------- */
// 圆角盒体：2D 圆角矩形再拉伸（比 hull 4 个圆柱干净，接缝处不会出 0.02 mm 薄片）
module rr2d(w, d, r) {
    hull() for (x = [r, w-r], y = [r, d-r])
        translate([x, y]) circle(r = r, $fn = 48);
}
module rbox(w, d, h, r) {
    linear_extrude(height = h) rr2d(w, d, r);
}
module cav(x = 0, y = 0, z = 0) translate([wall + x, wall + y, floor_th + z]) children();

module pcb_holes() {   // 载板安装孔（内腔坐标）
    for (x = [pcb_x0 + hole_inset, pcb_x0 + pcb_w - hole_inset],
         y = [pcb_y0 + hole_inset, pcb_y0 + pcb_d - hole_inset])
        translate([wall + x, wall + y, 0]) children();
}

// 支撑脚：着地 bw × bd（y = -h），贴箱底 tw × td（y = 0，向里多伸 0.4 避免共面），
// 四边同时往上收 → FDM（底面朝下）和 SLA 都不需要支撑。
// 反过来（着地窄、越往上越宽）会在最底层出现 90° 悬垂，脚边会塌，别那么做。
module rr(w, d, r) {         // 圆角矩形，居中
    hull() for (x = [-w/2 + r, w/2 - r], y = [-d/2 + r, d/2 - r])
        translate([x, y]) circle(r = r, $fn = 24);
}
module slab(w, d, r, th) {   // 水平薄板：y = 0…th，x/z 居中
    rotate([-90, 0, 0]) linear_extrude(height = th) rr(w, d, r);
}
module foot(bw, bd, tw, td, h, r) {
    hull() {
        translate([0, -h, 0]) slab(bw, bd, r, 0.02);
        translate([0, 0, 0]) slab(tw, td, max(r - 0.4, 0.4), 0.4);
    }
}

/* ---------- 底座 ---------- */
module base() {
    difference() {
        union() {
            difference() {
                rbox(outer_w, outer_d, floor_th + cav_h, corner_r);
                translate([wall, wall, floor_th - eps])
                    rbox(cav_w, cav_d, cav_h + 2*eps, max(corner_r - wall, 0.6));
            }

            // 垫高脚/棱：默认 4 个圆角支撑脚，避开底面进气孔；也可切回 2 条圆角长棱
        if (foot_style == "pads") {
            for (x = [foot_inset, outer_w - foot_inset - foot_w],
                 z = [foot_inset, floor_th + cav_h - foot_inset - foot_d])
                translate([x + foot_w/2, 0, z + foot_d/2])
                    foot(foot_w, foot_d, foot_tw, foot_td, foot_h, foot_r);
        } else {
            for (x = [wall + 0.2 + rail_w/2, wall + cav_w - rail_w/2 - 0.2])
                translate([x, 0, (floor_th + cav_h)/2])
                    foot(rail_w, floor_th + cav_h + 2*emb,
                         rail_w - 2, floor_th + cav_h + 2*emb, 5, 1.0);
        }

        // 四角立柱（盖板螺钉，通到顶）
            for (x = [2.6, cav_w - 2.6], y = [2.6, cav_d - 2.6])
                cav(x, y, -emb) cylinder(d = corner_boss, h = cav_h + emb, $fn = 28);

            // 充电模块不再垫在背板上：改为装在载板前侧（见 README）

            // 内腔保持干净：去掉托板/挡片/抵板柱，电池座直接贴底板点胶，载板靠盖板支柱固定

            // 隔离筋（底面外壁，-y 向外凸 2mm）：PMS 进风口在左侧(x 局部 6..18)，
            // 出风口在右侧(x 局部 27.8..43.8)，中间 x 局部≈24 竖一道筋，
            // 阻断排风沿外壁表面回吸到进风（datasheet 要求进出风间有结构隔离气流）
            translate([wall + pms_x0 + 24, -2, floor_th + 2])
                cube([2, 2, pms_h - 4]);
        }

        // 去顶
        translate([-eps, -eps, floor_th + cav_h - 0.01])
            cube([outer_w + 2*eps, outer_d + 2*eps, lid_th + 1]);

        // 四角立柱螺孔
        for (x = [2.6, cav_w - 2.6], y = [2.6, cav_d - 2.6])
            cav(x, y, cav_h - 10) cylinder(d = screw_pilot, h = 12, $fn = 12);

        // USB-C 开口（左壁；模块 Type-C 在短边、朝向 -x）
        // 外壁先挖 14 x 8 x 1.2 的凹槽，槽底再开 10.5 x 4.5 通孔：
        // 插头塑料包胶停在凹槽里，金属舌片能全插到位
        // 凹槽深 1.2，槽底到内腔壁厚 1.2 mm（wall 2.4 - 1.2）
        // y 用 wall+mod_y0 对齐模块实际 y 中心（原漏加 wall，偏低 2.4mm）
        translate([-1, wall + mod_y0 + mod_w/2 - 7, usbc_z - 4])
            cube([1.2 + 1, 14, 8]);
        translate([-1, wall + mod_y0 + mod_w/2 - 5.25, usbc_z - 2.25])
            cube([wall + 2, 10.5, 4.5]);


        // 左右侧壁通风槽（v2 暂去掉，最后再统一决定通风方案）
        // 后壁出风孔（v2 暂去掉，最后再统一决定通风方案）
        // 立放后的底面（原前壁）进气孔（v2 暂去掉，最后再统一决定通风方案）
        // 底面扎带孔（v2 去掉）

        // PMS5003 进/出风口（底面 y=0 墙；PMS 进出风面朝 -y 紧贴此壁）
        // PMS 进出风面是 50×21 长边面（L×H=50×21），进风与风扇出风在同一面上；
        // 进风口=4×Ø2.5（距面顶 2.45、距 -x 端 6 起、间距 4），风扇出风=圆心距 -x 端 35.8、居中高。
        // PMS 摆放：cav(pms_x0=20,0,0)，故面局部 (lx,lz) → 全局 X=wall+pms_x0+lx、Z=floor_th+lz。
        // 进风 4 孔：lx=6/10/14/18，lz=21-2.45=18.55 → X=28.4/32.4/36.4/40.4，Z=20.95
        for (i = [0 : 3])
            translate([wall + pms_x0 + 6 + i*4, -1, floor_th + 21 - 2.45])
                rotate([-90, 0, 0]) cylinder(d = 2.5, h = wall + 2, $fn = 16);
        // 风扇出风（圆心 Ø18，用户已核实物：PMS5003 出风口直径 18mm）
        translate([wall + pms_x0 + 35.8, -1, floor_th + 10.5])
            rotate([-90, 0, 0]) cylinder(d = 18, h = wall + 2, $fn = 32);

        // 传感器进风孔（右侧壁 x+ 面；正对 AHT20/BMP280 的 x 50–80 / y 35–55）
        // 沿 x 轴打穿右壁（x=94.8 外壁），小孔自然对流，与盖板 5 条出风槽形成对流路径
        // z 提到传感器顶部（z≈41），离盖板槽更近，对流路径更短
        for (y = [40, 46, 52])
            translate([outer_w - 1, wall + y, floor_th + pcb_z + pcb_th + 10])
                rotate([90, 0, 0]) cylinder(d = 4, h = wall + 2, $fn = 16);

    }
}

/* ---------- 盖板（含载板支柱）---------- */
module lid() {
    difference() {
        union() {
            rbox(outer_w, outer_d, lid_th, corner_r);
            // 内嵌唇边
            translate([wall + 0.25, wall + 0.25, -1.2])
                rbox(cav_w - 0.5, cav_d - 0.5, 1.5, max(corner_r - wall, 0.6));
            // 载板支柱（从盖板下表面往下垂）
            // 注意：这里不能用 cav()，cav() 会再加 floor_th，支柱会短 2.4 mm
            for (x = [pcb_x0 + hole_inset, pcb_x0 + pcb_w - hole_inset],
                 y = [pcb_y0 + hole_inset, pcb_y0 + pcb_d - hole_inset])
                translate([wall + x, wall + y, -(cav_h - pcb_z - pcb_th)])
                    cylinder(d = pillar_d, h = cav_h - pcb_z - pcb_th + 0.2, $fn = 24);
        }

        // 四角螺钉孔 + 沉台
        for (x = [wall + 2.6, wall + cav_w - 2.6],
             y = [wall + 2.6, wall + cav_d - 2.6]) {
            translate([x, y, -2]) cylinder(d = screw_hole, h = lid_th + 3, $fn = 16);
            translate([x, y, lid_th - 1.2]) cylinder(d = 5.4, h = lid_th, $fn = 20);
            // 唇边在四角让开：Φ2.8 螺钉孔原本会把唇边角切成 1 mm 刀口
            translate([x, y, -1.5]) cylinder(d = 6.5, h = 1.7, $fn = 32);
        }

        // 载板支柱底孔（从柱底往上，M2.5 自攻）
        for (x = [pcb_x0 + hole_inset, pcb_x0 + pcb_w - hole_inset],
             y = [pcb_y0 + hole_inset, pcb_y0 + pcb_d - hole_inset])
            translate([wall + x, wall + y, -(cav_h - pcb_z - pcb_th) - 0.5])
                cylinder(d = screw_pilot, h = 9, $fn = 12);

        // 2 个导光柱孔 Φ3（v2 去掉）

        // 传感器通风槽：立放后盖板朝前，槽是竖直的 → 不积灰、不用防尘罩
        // v2：5 条槽对齐 AHT20/BMP280 实际位置（x 50–80 / y 35–55）
        for (i = [0 : vent_n - 1])
            translate([wall + 50 + i*6.5, wall + 35, -2])
                cube([3.0, 20, lid_th + 4]);
    }
}


/* ---------- 示踪件：电池 / 模块 / 载板 / 传感器（% 修饰 = 仅预览，绝不导出） ---------- */
module mocks() {
    // PMS5003 本体 50(L=x) × 38(W=y) × 21(H=z)，进出风面(50×21)朝 -y 贴底板
    // 新方案：放最底，进出风朝底板；x 居中 20..70 避开两侧立柱
    %color("magenta") cav(pms_x0, 0, 0) cube([pms_l, pms_w, pms_h]);

    // 电池座 单节 18650 带簧片 78(x) × 22(y) × 21(z)，放 PMS 上方、贴背板(z=0)
    %color("orange") cav(5, bat_ys0, 0) cube([bat_l, bat_w, bat_h]);

    // 载板 80×60，z=27（盖板支柱下方）
    %color("darkgreen") cav(pcb_x0, pcb_y0, pcb_z) cube([pcb_w, pcb_d, pcb_th]);

    // TP4056 充电模块：装在载板上（z 在载板顶面之上），不在电池/PMS 范围
    %color("green") cav(mod_x0, mod_y0, pcb_z + pcb_th) cube([mod_l, mod_w, 5.6]);

    // 载板上的传感器（AHT20/BMP280，x 50–80 / y 35–55，用单个立方体代表）
    %color("gray") cav(50, 35, pcb_z + pcb_th) cube([30, 20, 10]);
}

if (part == "section") {           // 立放 + 剖开左壁，看内部前后关系
    rotate([90, 0, 0]) {
        difference() {
            union() {
                base();
                translate([0, 0, floor_th + cav_h]) lid();
                mocks();
            }
            translate([-6, -300, -300]) cube([61.4, 900, 900]);  // 切掉 x < 55.4
        }
    }
}

if (part == "base") base();
if (part == "lid")  lid();
if (part == "upright") {          // 使用姿态：盖板朝前、盒体竖立
    rotate([90, 0, 0]) {
        base();
        translate([0, 0, floor_th + cav_h]) lid();
    }
}
if (part == "all") {
    base();
    translate([outer_w + 8, 0, 0]) lid();
}
if (part == "ghost") {          // 调试：完整壳体（半透明）+ 虚拟示踪件，可看内部堆叠
    rotate([90, 0, 0]) {
        %color("cyan", 0.35) base();
        %color("cyan", 0.35) translate([0, 0, floor_th + cav_h]) lid();
        mocks();
    }
}
if (part == "topsec") {          // 调试：从顶面剖开（切掉 z > 30），露内部平面布局
    difference() {
        union() { base(); mocks(); }
        translate([-6, -6, 30]) cube([200, 200, 200]);
    }
}
