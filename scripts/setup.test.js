import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { test } from 'node:test'
import { fileURLToPath } from 'node:url'
import { checkCLITarget, installCLI } from './setup.js'

const script = fileURLToPath(new URL('setup.js', import.meta.url))
const source = fileURLToPath(new URL('../skills/devtools/SKILL.md', import.meta.url))

function sandbox(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'devtools-setup-'))
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }))
  return dir
}

function setup(home, ...args) {
  const result = spawnSync(process.execPath, [script, ...args], {
    encoding: 'utf8', env: { ...process.env, HOME: home, INIT_CWD: home },
  })
  return { ...result, output: result.stdout + result.stderr }
}

/** 只含一个脚本的假应用，按真实的目录结构摆放。 */
function fakeApp(dir, { id = 'com.example.DevTools', output = 'a: 1' } = {}) {
  const app = path.join(dir, 'DevTools.app')
  fs.mkdirSync(path.join(app, 'Contents/MacOS'), { recursive: true })
  fs.writeFileSync(path.join(app, 'Contents/Info.plist'),
    `<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>${id}</string></dict></plist>`)
  fs.writeFileSync(path.join(app, 'Contents/MacOS/DevTools'), `#!/bin/sh\necho '${output}'\n`, { mode: 0o755 })
  return app
}

test('skill 装到个人目录和项目目录，重复安装不报错', t => {
  const home = sandbox(t)
  fs.mkdirSync(path.join(home, 'my project'))
  for (let round = 0; round < 2; round++) {
    const result = setup(home, '--skill', '--project', 'my project')
    assert.equal(result.status, 0, result.output)
  }
  for (const root of [home, path.join(home, 'my project')]) {
    assert.deepEqual(fs.readFileSync(path.join(root, '.claude/skills/devtools/SKILL.md')), fs.readFileSync(source))
  }
})

test('同名 skill 内容不同时不覆盖，加 --force 才覆盖', t => {
  const home = sandbox(t)
  const file = path.join(home, '.claude/skills/devtools/SKILL.md')
  fs.mkdirSync(path.dirname(file), { recursive: true })
  fs.writeFileSync(file, '别人的内容')
  assert.equal(setup(home, '--skill').status, 1)
  assert.equal(fs.readFileSync(file, 'utf8'), '别人的内容')
  assert.equal(setup(home, '--skill', '--force').status, 0)
  assert.deepEqual(fs.readFileSync(file), fs.readFileSync(source))
})

test('用法有误或不能交互时报错并显示用法', t => {
  const home = sandbox(t)
  for (const args of [[], ['--nope'], ['--project']]) {
    const result = setup(home, ...args)
    assert.equal(result.status, 1)
    assert.match(result.output, /用法：npm run setup/)
  }
  assert.match(setup(home, '--project', '不存在').output, /没有这个目录/)
  assert.deepEqual(fs.readdirSync(home), [])
})

test('安装与更新应用，并建立命令', t => {
  const dir = sandbox(t)
  const target = { appDir: path.join(dir, 'Applications'), binDir: path.join(dir, 'bin') }
  const built = fakeApp(path.join(dir, 'build'))
  for (let round = 0; round < 2; round++) installCLI(built, target)
  assert.deepEqual(fs.readdirSync(target.appDir), ['DevTools.app'])
  assert.equal(fs.readlinkSync(path.join(target.binDir, 'devtools')),
    path.join(target.appDir, 'DevTools.app/Contents/MacOS/DevTools'))
})

test('不覆盖别人的同名应用和同名命令', t => {
  const dir = sandbox(t)
  const target = { appDir: path.join(dir, 'Applications'), binDir: path.join(dir, 'bin') }
  const other = fakeApp(target.appDir, { id: 'org.other.DevTools' })
  assert.throws(() => checkCLITarget(target), /另一个同名应用/)
  fs.rmSync(other, { recursive: true })
  fs.mkdirSync(target.binDir)
  fs.writeFileSync(path.join(target.binDir, 'devtools'), '')
  assert.throws(() => checkCLITarget(target), /另一个同名命令/)
})

test('拷贝失败时旧版仍然可用', t => {
  const dir = sandbox(t)
  const target = { appDir: path.join(dir, 'Applications'), binDir: path.join(dir, 'bin') }
  installCLI(fakeApp(path.join(dir, 'build')), target)
  assert.throws(() => installCLI(path.join(dir, '不存在.app'), target), /无法写入/)
  assert.deepEqual(fs.readdirSync(target.appDir), ['DevTools.app'])
  assert.ok(fs.existsSync(path.join(target.binDir, 'devtools')))
})
