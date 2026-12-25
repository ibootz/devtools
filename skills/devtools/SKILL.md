---
name: devtools
description: 用本机命令 devtools 转换文本，代替临时编写脚本。Use when 要美化或压缩 HTML/CSS/SCSS/LESS/JS/ERB/XML/SQL；JSON 与 YAML、CSV、PHP 数组、PHP serialize 互转；HTML 转 JSX、SVG 转 CSS；由 JSON 生成类型定义、由 cURL 生成请求代码；解码 JWT、查 Cron 触发时间、生成二维码。
---

先运行 `devtools --help`，从中选命令和选项；`devtools <命令> --help` 只看一个命令。

- 大段内容用文件或管道传入，短内容用 `--text '内容'`：

  ```sh
  devtools sql query.sql --indent 4
  pbpaste | devtools json2code --lang swift --name User
  devtools cron --text '0 9 * * 1-5' --count 3
  ```

- 结果只写到标准输出，源文件保持不变。要改写源文件时，先输出到临时文件，退出码为 0 再替换。
- 退出码 1 表示内容有误，按标准错误里的原因修正内容；2 表示用法有误，对照 `--help` 修正参数。
- `jwt` 只解码，不校验签名，结果不能当作令牌可信的依据。
- 项目自带格式化配置（Prettier、ESLint 等）时，项目源码用项目自己的格式化命令。
- 提示找不到 `devtools` 时，告诉用户在 DevTools 仓库里运行 `npm run setup` 安装，本次改用其他办法完成。
