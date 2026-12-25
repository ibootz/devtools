// 安装向导：npm run setup。本文件只用于 macOS。
import { spawnSync } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import readline from 'node:readline'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { parseArgs } from 'node:util'

const repo = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..')
const skillSource = path.join(repo, 'skills/devtools')

const usage = `用法：npm run setup [-- 选项]

不带选项时逐项询问。选项可以组合：
  --cli              安装应用和命令行 devtools
  --skill            安装 skill，对所有项目生效（~/.claude/skills）
  --project <目录>   安装 skill，只对这个项目生效（<目录>/.claude/skills）
  --force            已有内容不同的同名 skill 时直接覆盖
  --help             显示本说明
`

/** 可以预见的失败：只显示原因，不显示调用栈。 */
class SetupError extends Error {}

const exists = file => fs.lstatSync(file, { throwIfNoEntry: false }) !== undefined

function run(command, args, options) {
  const result = spawnSync(command, args, { encoding: 'utf8', maxBuffer: 1 << 28, ...options })
  if (result.error) throw result.error
  return result
}

function expandHome(input) {
  return input === '~' || input.startsWith('~/') ? path.join(os.homedir(), input.slice(1)) : input
}

/** xcode-select 可能指向不含 xcodebuild 的命令行工具，此时改用「应用程序」里的 Xcode。 */
function findDeveloperDir() {
  const selected = run('xcode-select', ['-p']).stdout.trim()
  const candidates = [process.env.DEVELOPER_DIR, selected, '/Applications/Xcode.app/Contents/Developer']
  const found = candidates.find(dir => dir && fs.existsSync(path.join(dir, 'usr/bin/xcodebuild')))
  if (!found) throw new SetupError('没有找到 Xcode。请先从 App Store 安装 Xcode 并打开一次，再重新运行')
  return found
}

export function buildApp() {
  const developerDir = findDeveloperDir()
  const derivedData = path.join(repo, 'build/DerivedData')
  const result = run(path.join(developerDir, 'usr/bin/xcodebuild'), [
    '-project', path.join(repo, 'DevTools.xcodeproj'), '-scheme', 'DevTools', '-configuration', 'Release',
    '-derivedDataPath', derivedData, 'ONLY_ACTIVE_ARCH=YES', 'build',
  ], { env: { ...process.env, DEVELOPER_DIR: developerDir } })
  if (result.status !== 0) {
    const log = path.join(repo, 'build/setup.log')
    fs.mkdirSync(path.dirname(log), { recursive: true })
    fs.writeFileSync(log, result.stdout + result.stderr)
    const errors = [...new Set((result.stdout + result.stderr).split('\n').filter(line => line.includes('error:')))]
    throw new SetupError(['构建失败', ...errors.slice(0, 5), `完整日志：${log}`].join('\n'))
  }
  return path.join(derivedData, 'Build/Products/Release/DevTools.app')
}

/** 目标位置能否安装；构建要一两分钟，先检查完再开始。 */
export function checkCLITarget({ appDir, binDir }) {
  const app = path.join(appDir, 'DevTools.app')
  const executable = path.join(app, 'Contents/MacOS/DevTools')
  if (exists(app)) {
    const id = run('plutil', ['-extract', 'CFBundleIdentifier', 'raw', path.join(app, 'Contents/Info.plist')]).stdout.trim()
    if (id !== 'com.example.DevTools') throw new SetupError(`${app} 是另一个同名应用，没有覆盖。请先把它移走`)
    const running = run('ps', ['-axo', 'comm=']).stdout.split('\n').includes(executable)
    if (running) throw new SetupError('DevTools 正在运行，请先退出它，再重新运行')
  }
  const link = path.join(binDir, 'devtools')
  if (exists(link)) {
    const target = fs.lstatSync(link).isSymbolicLink() ? fs.readlinkSync(link) : ''
    if (!target.endsWith('/DevTools.app/Contents/MacOS/DevTools')) {
      throw new SetupError(`${link} 是另一个同名命令，没有覆盖。请先把它移走`)
    }
  }
  return { app, executable, link }
}

export function installCLI(built, { appDir, binDir }) {
  const { app, executable, link } = checkCLITarget({ appDir, binDir })
  fs.mkdirSync(appDir, { recursive: true })
  fs.mkdirSync(binDir, { recursive: true })

  // 先完整拷贝到旁边再换上，中途失败时旧版仍然可用
  const staged = path.join(appDir, `.DevTools-${process.pid}.app`)
  try {
    const copy = run('ditto', [built, staged])
    if (copy.status !== 0) throw new SetupError(`无法写入 ${appDir}：${copy.stderr.trim()}`)
    fs.rmSync(app, { recursive: true, force: true })
    fs.renameSync(staged, app)
  } finally {
    fs.rmSync(staged, { recursive: true, force: true })
  }
  fs.rmSync(link, { force: true })
  fs.symlinkSync(executable, link)

  const check = run(link, ['json2yaml', '--text', '{"a":1}'])
  if (check.stdout !== 'a: 1\n') throw new SetupError(`装好后无法运行 ${link}：${check.stderr.trim() || check.signal || '没有输出'}`)
  return { app, link }
}

const skillFile = skillsDir => path.join(skillsDir, 'devtools/SKILL.md')

/** 目标位置已有内容不同的同名 skill。 */
export function skillDiffers(skillsDir) {
  const file = skillFile(skillsDir)
  if (!fs.existsSync(file)) return exists(path.dirname(file))
  return !fs.readFileSync(file).equals(fs.readFileSync(path.join(skillSource, 'SKILL.md')))
}

export function installSkill(skillsDir) {
  const file = skillFile(skillsDir)
  fs.mkdirSync(path.dirname(file), { recursive: true })
  fs.copyFileSync(path.join(skillSource, 'SKILL.md'), file)
  return file
}

export function projectSkillsDir(input) {
  const dir = path.resolve(process.env.INIT_CWD ?? process.cwd(), expandHome(input.trim()))
  if (!fs.statSync(dir, { throwIfNoEntry: false })?.isDirectory()) throw new SetupError(`没有这个目录：${dir}`)
  return path.join(dir, '.claude/skills')
}

const userSkillsDir = () => path.join(os.homedir(), '.claude/skills')

/** 逐项询问，返回与命令行选项相同的结构。 */
async function askChoices(ask) {
  const cli = await askYesNo(ask, '安装应用和命令行 devtools？需要 Xcode，构建约一两分钟', true)
  console.log('\n安装 skill？装了之后 Claude Code 会主动使用 devtools\n  1  所有项目都能用\n  2  只给一个项目用\n  3  不装')
  for (;;) {
    const answer = (await ask('请选择 [1]：')).trim() || '1'
    if (answer === '1') return { cli, skill: true }
    if (answer === '3') return { cli }
    if (answer !== '2') continue
    for (;;) {
      const project = (await ask('项目目录：')).trim()
      try {
        if (project) {
          projectSkillsDir(project)
          return { cli, project }
        }
      } catch (error) {
        if (!(error instanceof SetupError)) throw error
        console.log(error.message)
      }
    }
  }
}

async function askYesNo(ask, question, fallback) {
  for (;;) {
    const answer = (await ask(`${question} [${fallback ? 'Y/n' : 'y/N'}]：`)).trim().toLowerCase()
    if (!answer) return fallback
    if (['y', 'yes', '是'].includes(answer)) return true
    if (['n', 'no', '否'].includes(answer)) return false
  }
}

async function setup(choices, ask) {
  const skillsDirs = []
  if (choices.skill) skillsDirs.push(userSkillsDir())
  if (choices.project !== undefined) skillsDirs.push(projectSkillsDir(choices.project))

  // 会失败或要确认的事都放在构建之前
  const skipped = new Set()
  for (const dir of skillsDirs) {
    if (choices.force || !skillDiffers(dir)) continue
    const file = skillFile(dir)
    if (!ask) throw new SetupError(`${file} 已存在且内容不同，没有覆盖。确认覆盖请加 --force`)
    if (!await askYesNo(ask, `${file} 已存在且内容不同，覆盖？`, false)) skipped.add(dir)
  }

  if (choices.cli) {
    let appDir = '/Applications'
    try {
      fs.accessSync(appDir, fs.constants.W_OK)
    } catch {
      appDir = path.join(os.homedir(), 'Applications')
    }
    const target = { appDir, binDir: path.join(os.homedir(), '.local/bin') }
    checkCLITarget(target)
    console.log('\n正在构建……')
    const { app, link } = installCLI(buildApp(), target)
    console.log(`已安装应用：${app}\n已安装命令：${link}`)
    if (!(process.env.PATH ?? '').split(path.delimiter).includes(target.binDir)) {
      console.log(`\n${target.binDir} 不在 PATH 里。把下面这行加进 ~/.zshrc，再重开终端：\n  export PATH="$HOME/.local/bin:$PATH"\n`)
    }
  }
  for (const dir of skillsDirs) {
    console.log(skipped.has(dir) ? `已跳过 skill：${skillFile(dir)}` : `已安装 skill：${installSkill(dir)}`)
  }
}

async function main() {
  let choices
  try {
    choices = parseArgs({
      options: {
        cli: { type: 'boolean' }, skill: { type: 'boolean' }, project: { type: 'string' },
        force: { type: 'boolean' }, help: { type: 'boolean' },
      },
    }).values
  } catch (error) {
    throw new SetupError(`${error.message}\n\n${usage}`)
  }
  if (choices.help) return console.log(usage)
  if (process.platform !== 'darwin') throw new SetupError('DevTools 只支持 macOS')

  if (choices.cli || choices.skill || choices.project !== undefined) return setup(choices)
  if (!process.stdin.isTTY) throw new SetupError(`当前终端不能交互，请用选项指定要装什么\n\n${usage}`)

  const terminal = readline.createInterface({ input: process.stdin, output: process.stdout })
  terminal.on('close', () => {
    // 正常结束时已摘掉本监听；走到这里是按了 Ctrl-C 或 Ctrl-D
    console.log('\n已取消')
    process.exit(130)
  })
  const ask = question => new Promise(resolve => terminal.question(question, resolve))
  try {
    const answers = { ...await askChoices(ask), force: choices.force }
    if (!answers.cli && !answers.skill && answers.project === undefined) return console.log('没有选择任何内容')
    await setup(answers, ask)
  } finally {
    terminal.removeAllListeners('close')
    terminal.close()
  }
}

if (import.meta.url === pathToFileURL(fs.realpathSync(process.argv[1])).href) {
  main().catch(error => {
    console.error(error instanceof SetupError ? `\n${error.message}` : error)
    process.exitCode = 1
  })
}
