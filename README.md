# 芯片后端设计入门讲义

讲义源码是 LaTeX，成品是 `讲义.pdf`。

## 编译方式

- **首次 / 并行全量编译**（自动多核并行预编译所有 TikZ 配图并生成 `讲义.pdf`）：
  ```bash
  make            # 默认 JOBS=16，可按 CPU 核数调整如 make JOBS=32
  ```
- **日常增量编译**（文字修改不重绘已有配图，或直接运行 `latexmk`）：
  ```bash
  make fast
  ```
- **单章快速编译**（编辑单个章节时仅重编该章，保留目录与跨章引用编号）：
  ```bash
  make ch CH=s2-01-sta-basics
  ```
- **清理**：`make clean` 清理临时辅助文件（保留 `tikz-cache/`）；`make clean-tikz` 清空 TikZ 缓存以强制重绘全图。

## 目录结构

- `main.tex`：总文件，按阶段 `\include` 各章
- `preamble.tex`：公共导言区（字体、宏包、方框样式与 TikZ 外置缓存配置）
- `chapters/`：每章一个文件，`sX-YY-*.tex` 表示阶段 X 第 YY 章
- `figures/`：外部生成图表（大部分结构图用 TikZ 直接画在章节内，缓存于 `tikz-cache/`）
