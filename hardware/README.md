# hardware — EasyEDA Pro 硬件工程

本目录存放嘉立创EDA专业版（EasyEDA Pro）的文件夹化工程（`.eprj3`），
与根目录的 ESPHome 配置对应，用 Git 跟踪。

## 目录

| 工程 | 说明 |
|---|---|
| `室内天气站/` | 锂电池天气站载板，原理图见 `docs/weatherstation-battery.md`；P1=载板，P2=外设/唤醒 |

`.eprj3` 是逐行 JSON 记录（`type` 字段区分 COMPONENT/WIRE/ATTR…），
可读、可 diff，适合 Git；`.gitattributes` 已把它按文本处理。

## 工作副本与同步

LCEDA 工程库仍是工作副本：

```
~/文档/LCEDA-Pro/projects/<工程名>/
```

仓库里的 `hardware/<工程名>/` 是它的同步快照。**不要直接手改快照**，
改动一律在 LCEDA 里做，然后同步：

```bash
# 1. 在 LCEDA 里保存全部文档
# 2. 同步到仓库
scripts/sync-lceda-project.sh 室内天气站

# 3. 检查差异并提交
git diff --stat -- 'hardware/室内天气站'
git add 'hardware/室内天气站'
git commit -m "hardware: update 室内天气站 schematic"
```

脚本从 `$LCEDA_PROJECTS`（可选）或 `~/文档/LCEDA-Pro/projects` 查找工程目录，
用 `rsync -a --delete` 镜像，所以 LCEDA 里删除的图页/文件也会从快照删除。

工程库只有一处：`~/文档/LCEDA-Pro/projects/`（2026-12-02 把旧
`~/Dev/LCEDA-Pro/projects/` 合并进来，旧目录已停用）。LCEDA 的数据根也是
`~/文档/LCEDA-Pro`（数据库、配置、日志在这里），其 `config.json` 的
`APP_PROJECT_DIR` 指向自身；不要再让两边互指。

## 还原 / 换机器

- 直接打开：LCEDA Pro → 打开本地工程，选择 `hardware/<工程名>/<工程名>.eprj3`。
- 或把整个目录复制回 `~/文档/LCEDA-Pro/projects/` 后重启 LCEDA。
- 工程依赖团队库（system library `lceda-std`）中的器件/符号/封装；
  快照本身不内嵌这些库，换账号时需确保团队库可见。

## 注意

- 快照来自 LCEDA 的保存结果；提交前先看 `git diff`，不要提交未保存的中间状态。
- 原理图/PCB 的校验（DRC、连接检查）在 LCEDA 侧执行，Git 只负责版本历史。
