// Single source for the latest package notes and the optional in-game reader.
const fs = require('node:fs')
const path = require('node:path')
const assert = require('node:assert/strict')
const read = file => fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '').replace(/\r\n/g, '\n')
function render(toc, history, tag) {
  const version = toc.match(/^## Version:\s*(.+)$/m)[1].trim()
  const title = toc.match(/^## Title:\s*(.+)$/m)[1].trim().replace(/ \(DaylightUI Plugin\)$/, '')
  const sections = history.trim().replace(/^# Changelog\s+/, '').split(/(?=^#{1,2} (?:Unreleased|v?\d+\.\d+\.\d+)\b)/m)
  const current = sections[0].trim()
  const heading = current.split('\n')[0].replace(/^#+ v?/, '')
  assert(heading === 'Unreleased' || heading === version, 'First changelog heading must be Unreleased or the TOC version')
  if (tag) assert(heading === version && tag === 'v'+version, 'Finalize the changelog before tagging')
  const lines = current.split('\n').slice(1).filter(s => s.trim())
  const groups = ['### New','### Improved','### Fixed']
  let last = -1, bullets = 0
  for (const line of lines) {
    const group = groups.indexOf(line)
    if (group !== -1) {
      assert(group > last && (last < 0 || bullets), 'Omit empty or repeated sections and use New, Improved, Fixed order')
      last = group
      bullets = 0
    } else {
      assert(last >= 0 && /^- \S/.test(line), 'Use a single line per player-facing bullet under ### New, Improved or Fixed')
      bullets++
    }
  }
  assert(bullets > 0, 'Missing release notes')
  const files = {'RELEASE.md':current+'\n'}
  if (/^WhatsNew\.lua$/m.test(toc)) {
    const rows = []
    for (const section of sections.slice(0,2)) {
      for (const raw of section.trim().split('\n')) {
        const line = raw.trim()
        if (!line) continue
        const level = /^#{1,2} /.test(line) ? 'version' : /^### /.test(line) ? 'heading' : 'item'
        const text = line.replace(/^(?:#+|-)\s+/, '').replace(/\*\*|\x60/g,'').replace(/\[([^\]]+)\]\([^)]+\)/g,'$1').replace(/\|/g,'||')
        rows.push('    {'+JSON.stringify(level)+', '+JSON.stringify(text)+'},')
      }
    }
    files['WhatsNew.lua'] = [
      '-- Generated from CHANGELOG.md by tools/release-notes.cjs --write.',
      'local addon, ns = ...',
      'local notes = {', ...rows, '}',
      'function ns.ShowWhatsNew()',
      '    LibStub("StewardProfiles-1.0"):ShowNews(addon, '+JSON.stringify(title)+', notes)',
      'end', ''
    ].join('\n')
  }
  return files
}
if (require.main === module) {
  const root = path.resolve(__dirname,'..')
  const tocs = fs.readdirSync(root).filter(n => n.endsWith('.toc'))
  assert.equal(tocs.length,1)
  const tag = process.env.GITHUB_REF_TYPE === 'tag' && process.env.GITHUB_REF_NAME
  const files = render(read(path.join(root,tocs[0])),read(path.join(root,'CHANGELOG.md')),tag)
  assert(/^\s*filename:\s*RELEASE\.md\s*$/m.test(read(path.join(root,'.pkgmeta'))),'Check manual-changelog in .pkgmeta')
  for (const [name,value] of Object.entries(files)) {
    const file = path.join(root,name)
    if (process.argv.includes('--write')) fs.writeFileSync(file,value)
    assert(read(file)===value,name+' is stale. Run node tools/release-notes.cjs --write')
  }
  console.log('Verified '+Object.keys(files).join(', '))
}
module.exports = {render}
