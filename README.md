# 芯片后端设计入门讲义

讲义源码是 LaTeX，成品是 `讲义.pdf`。

编译：在本目录运行 `latexmk`（配置在 `.latexmkrc`，用 xelatex）。

- `main.tex`：总文件，按阶段 `\include` 各章
- `preamble.tex`：公共导言区（字体、宏包、方框样式）
- `chapters/`：每章一个文件，`sX-YY-*.tex` 表示阶段 X 第 YY 章
- `figures/`：需要外部图片时放这里（大部分图用 TikZ 直接画在章节里）
