// 天气站电池版壳体 v3（三台共用；主卧另加 PMS 背包）
// 结构：底板 + 四壁 + 盖板；载板**挂在盖板下方**的 4 根柱子上（开盖即见电池），
//       电池和充电/升压模块都装在内腔底部，深仓不占载板面积。
//
// 重新生成：
//   openscad -o base.stl  --export-format binstl -D part=\"base\"  weatherstation-box.scad
//   openscad -o lid.stl   --export-format binstl -D part=\"lid\"   weatherstation-box.scad
//   xvfb-run -a openscad -o preview.png --imgsize=1600,1100 --viewall weatherstation-box.scad
//
// 单位 mm。坐标：x 向右、y 向里、z 向上；y=0 是正面（USB-C 那一面）。

/* ---------- 参数 ---------- */
wall      = 2.4;    // 侧壁厚
floor_th  = 2.4;    // 底板厚
lid_th    = 3.0;    // 盖板厚
corner_r  = 6;      // 外形圆角（R4 时四角 Φ5.4 沉台只剩 0.11 mm 刀刃，嘉立创按壁薄拒单）

cav_w     = 90;     // 内腔宽（x）
cav_d     = 68;     // 内腔深（y）
cav_h     = 48;     // 内腔高（z，从底板内侧算）

pcb_w     = 80;
pcb_d     = 60;
pcb_x0    = 5;
pcb_y0    = 4;
pcb_th    = 1.6;   // 载板厚度
pcb_z     = 27;     // 载板底面距底板内侧
hole_inset = 3.5;   // 载板安装孔距板边

bat_l     = 78.0;   // 电池仓（单节 18650 + 带簧片电池座 78 × 22 × 21）
bat_w     = 22.0;
bat_h     = 21.0;
bat_y0    = 7;      // 电池仓起始 y（立放后在最下面）

mod_l     = 29.3;   // TP4056 模块
mod_w     = 17.5;
mod_lift  = 6;      // 垫台高度
mod_x0    = 5;      // 模块在载板前侧的位置（Type-C 朝 -x）
mod_y0    = 12;     // 立放后离底面 12 mm（避开盖板载板柱 Φ6 @(8.5,7.5)）

usbc_w    = 10;     // USB-C 开口（开在左壁，模块 Type-C 朝 -x）
usbc_h    = 4.2;
usbc_z    = floor_th + pcb_z + pcb_th + 6 + 2.8;  // 模块在载板前侧：≈39.8
vent_x0   = 42;     // 前壁传感器进风槽起始 x
vent_n    = 6;      // 右侧（传感器区）槽数
vent_nl   = 3;      // 左侧（升压/充电区）追加槽数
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

            // 电池座定位（单节 18650 + 带簧片座）：托板承重、两侧挡对齐，装好点胶固定
            cav(2, bat_y0 - 4, -emb) cube([cav_w - 4, 4, bat_h + 2]);            // 托板
            cav(2, bat_y0 - 1, -emb) cube([1.5, bat_w + 2, 10]);                  // 左挡
            cav(bat_l + 2 - 1.5, bat_y0 - 1, -emb) cube([1.5, bat_w + 2, 10]);    // 右挡
            cav(2, bat_y0 - 1, bat_h) cube([bat_l, 1.5, 10]);                     // 后挡（贴背板）
        }

        // 去顶
        translate([-eps, -eps, floor_th + cav_h - 0.01])
            cube([outer_w + 2*eps, outer_d + 2*eps, lid_th + 1]);

        // 四角立柱螺孔
        for (x = [2.6, cav_w - 2.6], y = [2.6, cav_d - 2.6])
            cav(x, y, cav_h - 10) cylinder(d = screw_pilot, h = 12, $fn = 12);

        // USB-C 开口（左壁；模块 Type-C 在短边、朝向 -x）
        // 外壁先挖 14 x 8 x 2.2 的凹槽，槽底再开 10.5 x 4.5 通孔：
        // 插头塑料包胶停在凹槽里，金属舌片能全插到位
        translate([-1, mod_y0 + mod_w/2 - 7, usbc_z - 4])
            cube([2.2 + 1, 14, 8]);
        translate([-1, mod_y0 + mod_w/2 - 5.25, usbc_z - 2.25])
            cube([wall + 2, 10.5, 4.5]);


        // 左右侧壁通风槽（立放后竖直，不积灰；跨过载板两侧的 2.6 缝隙对流）
        for (i = [0 : 3])
            for (sx = [0, 1]) {
                translate([sx ? wall + cav_w - 1 : -1, 34, 24 + i*6])
                    cube([wall + 2, 26, 3]);
            }

        // 后壁出风孔（高位，形成前后对流）
        for (i = [0 : 3])
            translate([wall + 48 + i*6, wall + cav_d - 1, 45])
                rotate([-90, 0, 0]) cylinder(d = 4, h = wall + 2, $fn = 16);



        // 立放后的底面（原前壁）进气孔：2 排 × 3 个 ⌀4
        // z = 32 / 42 在前仓（电池托板 z 0…23 之后），气流直接进传感器腔
        for (x = [40, 55, 70], z = [32, 42])
            translate([x, -1, z]) rotate([-90, 0, 0])
                cylinder(d = 4, h = wall + 2, $fn = 16);

        // 背部 PMS 排线出线口（立放后是背板右上角；8P 排线绕过载板右缘出来）
        // 8P 2.54 母头胶壳宽约 20.3 mm，开口 22 × 12 才能让插头通过
        translate([66, 42, -1]) cube([22, 12, floor_th + 2]);

        // 底面扎带孔（把电池盒/模块固定在底板上，可选）
        for (x = [10, cav_w - 10])
            cav(x, bat_y0 + 8, -1) cube([8, 2.5, floor_th + 2]);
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

        // 2 个导光柱孔 Φ3：LED1(u=3,c=1)、LED2(u=8,c=1)，0603；
        // 模块装成 LED 靠上的一条长边（离底面 20.5），避开四角螺钉
        for (ex = [mod_x0 + 3, mod_x0 + 8])
            translate([ex, mod_y0 + mod_w - 1, -2]) cylinder(d = 3, h = lid_th + 4, $fn = 20);

        // 传感器通风槽：立放后盖板朝前，槽是竖直的 → 不积灰、不用防尘罩
        for (i = [0 : vent_n - 1])
            translate([wall + 36 + i*6.5, wall + 26, -2])
                cube([3.0, 32, lid_th + 4]);
        // 左侧追加同规格槽：给 U6 升压模块/TPS61023 与 C12 散热
        for (i = [-vent_nl : -1])
            translate([wall + 36 + i*6.5, wall + 26, -2])
                cube([3.0, 32, lid_th + 4]);
    }
}


/* ---------- 示踪件：电池 / 模块 / 载板 / 传感器（仅用于剖切示意） ---------- */
module mocks() {
    color("orange") cav(2, bat_y0, 0) cube([75.6, 41.8, 19.7]);              // 2×18650 盒
    color("green") cav(mod_x0, mod_y0, mod_lift) cube([mod_l, mod_w, 5.6]);   // TP4056
    color("teal")  cav(mod_x0 + 34, mod_y0, mod_lift) cube([17.8, 11.3, 5.6]);// TPS61023
    color("darkgreen") cav(pcb_x0, pcb_y0, pcb_z) cube([pcb_w, pcb_d, 1.6]);  // 载板
    color("white") cav(56, 30, pcb_z + 1.6) cube([11, 15, 10]);               // AHT20（带针）
    color("white") cav(56, 48, pcb_z + 1.6) cube([15.2, 11.3, 11.1]);         // BMP280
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
