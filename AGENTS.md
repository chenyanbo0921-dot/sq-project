# 项目说明（给接管本目录的 agent）

本目录是《诗晴狼车》的续写工程。

**第一件事：读 `交接.md`。**

那份文件包含：项目是什么、路径变了怎么办、怎么跑体检、九条线分工、写权限与编号段、六条硬规矩、已完成/待办、已知问题。

## 三条最要紧的

1. **`诗晴\01_原作\` 全体只读**——原作全文与文风标准，任何人不得修改。
2. **写作层零数字**——正文/派单/提示词里不许出现 `B=6`、`敏感度 8` 这类数值；她此刻的状态只能写成可观察的表现（见 `诗晴\02_设定\32_堕落表现阶梯.md`）。
3. **不要在 `诗晴\02_设定\00–19` 新建文件**——那是冻结段。各线按号段写入，详见 `诗晴\00_工作流\16_写权限与编号分配.md`。

## 体检命令

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "诗晴\99_工具\检查.ps1"
```

**已知账**：断链 42 处、重复 2 组。**都是历史遗留，不要试图修好。**

## 改 `.ps1` 的注意

必须保存为 **UTF-8 with BOM**。用 `edit` 工具改会剥掉 BOM，改完要补：

```powershell
$f='路径.ps1'
$t=[System.IO.File]::ReadAllText($f,[System.Text.Encoding]::UTF8)
[System.IO.File]::WriteAllText($f,$t,(New-Object System.Text.UTF8Encoding($true)))
```
