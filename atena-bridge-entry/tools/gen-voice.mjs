// Dev-only MNEME voice generator. NOT shipped/loaded by FXServer.
// Reads the SSOT lines from ../shared/config.lua (Bridge.lines), synthesizes one mp3 per line into
// ../nui/audio/<beat>_<n>.mp3, then measures each clip with ffprobe and writes ../nui/audio/manifest.json
// ({ beat: [durationMs, ...] }). The bridge reads that manifest at runtime so a line is held for exactly
// its clip length (spec seam: line duration = clip duration, no longer a text-length estimate).
//
// Two interchangeable TTS backends — pick with TTS= (default 'edge'):
//   bun run gen                                  — edge-tts (free, no key, it-IT-IsabellaNeural)
//   VOICE=it-IT-ElsaNeural bun run gen           — swap the edge voice
//   TTS=eleven bun run gen                       — ElevenLabs (needs ELEVENLABS_API_KEY + ELEVEN_VOICE_ID)
//
// ElevenLabs env (TTS=eleven):
//   ELEVENLABS_API_KEY   (required) — free tier: elevenlabs.io → Profile → API key. NEVER commit it.
//   ELEVEN_VOICE_ID      (required) — pick a voice in the ElevenLabs library, copy its ID.
//   ELEVEN_MODEL         (default eleven_v3) — most expressive, honours [audio tags]; v2 = eleven_multilingual_v2.
//   ELEVEN_STABILITY     (default 0.35) — LOW = broad emotional range (Creative) → theatrical delivery.
//   ELEVEN_SIMILARITY    (default 0.8)  — voice-similarity boost.
//   ELEVEN_STYLE         (default 0.0)  — style exaggeration (keep low for a flat clinical read).
//   ELEVEN_SPEED         (default 0.7)  — 0.7-1.2 (0.7 = slowest); below 1 slows the delivery (cinematic pace).
//
// Backend-agnostic from here down: both write an mp3 per line, ffprobe measures it, manifest is identical.
// Requires internet + ffprobe on PATH. edge-tts hits Microsoft's neural endpoint (free, no key).

import { execFileSync } from 'node:child_process'
import { readFileSync, writeFileSync, rmSync, readdirSync, renameSync, mkdirSync, existsSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { dirname, join } from 'node:path'

const HERE = dirname(fileURLToPath(import.meta.url))
const CONFIG = join(HERE, '..', 'shared', 'config.lua')
const OUTDIR = join(HERE, '..', 'nui', 'audio')
const BACKEND = (process.env.TTS || 'edge').toLowerCase() // 'edge' (free, default) | 'eleven'

// ── parse Bridge.lines out of config.lua ──────────────────────────────────────────────────────────
// config.lua is the single source of truth for the copy. Rather than duplicate the lines here, extract
// them: brace-match the `Bridge.lines = { ... }` block, then walk it for `beat = {` headers and the
// Lua single-quoted strings under each (handling \' and \\ escapes). Flat one-level table, no inner braces.
// Strip Lua comments (-- to end of line) BEFORE parsing, but never inside a single-quoted string — a comment
// like `-- she's a voice` would otherwise open a fake string on the apostrophe and swallow real lines/braces.
function stripComments(src) {
  let out = '', inStr = false
  for (let i = 0; i < src.length; i++) {
    const c = src[i]
    if (inStr) {
      out += c
      if (c === '\\') { out += src[++i] ?? '' ; continue }
      if (c === "'") inStr = false
      continue
    }
    if (c === "'") { inStr = true; out += c; continue }
    if (c === '-' && src[i + 1] === '-') { while (i < src.length && src[i] !== '\n') i++; out += '\n'; continue }
    out += c
  }
  return out
}

function parseLines(rawSrc) {
  const src = stripComments(rawSrc)
  const start = src.indexOf('Bridge.lines')
  const open = src.indexOf('{', start)
  let depth = 0, end = -1
  for (let i = open; i < src.length; i++) {
    const c = src[i]
    if (c === "'") { i = skipString(src, i); continue } // don't count braces inside strings
    if (c === '{') depth++
    else if (c === '}') { if (--depth === 0) { end = i; break } }
  }
  const body = src.slice(open + 1, end)
  const lines = {}
  let cur = null
  const tok = /(\w+)\s*=\s*\{|'((?:\\.|[^'\\])*)'/g
  let m
  while ((m = tok.exec(body))) {
    if (m[1] !== undefined) { cur = m[1]; lines[cur] = [] }
    else if (cur) lines[cur].push(m[2].replace(/\\'/g, "'").replace(/\\\\/g, '\\'))
  }
  return lines
}
function skipString(src, i) { // i points at opening quote; return index of closing quote
  for (i++; i < src.length; i++) { if (src[i] === '\\') i++; else if (src[i] === "'") return i }
  return src.length
}

function durationMs(file) {
  const out = execFileSync('ffprobe', [
    '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', file,
  ]).toString().trim()
  return Math.round(parseFloat(out) * 1000)
}

// Eleven v3 audio tags like [softly]/[sighs] are ONLY understood by v3 — any other engine (edge-tts,
// Eleven multilingual v2) would read them aloud. Strip them (and tidy the gap) before synth on those.
function stripTags(text) {
  return text.replace(/\[[^\]]*\]/g, '').replace(/\s+/g, ' ').trim()
}

// ── TTS backends ──────────────────────────────────────────────────────────────────────────────────
// Each backend returns { label, synth(text, dest) → writes an mp3 at dest, close() }. The driver below
// is backend-agnostic: it only ever calls synth()/close(), so adding a third backend never touches it.

async function edgeBackend() {
  const { MsEdgeTTS, OUTPUT_FORMAT } = await import('msedge-tts')
  const VOICE = process.env.VOICE || 'it-IT-IsabellaNeural'
  const RATE = process.env.RATE || '-6%' // a touch slower than default — clinical, deliberate MNEME cadence
  const tts = new MsEdgeTTS()
  await tts.setMetadata(VOICE, OUTPUT_FORMAT.AUDIO_24KHZ_48KBITRATE_MONO_MP3)
  return {
    label: `edge ${VOICE} rate=${RATE}`,
    async synth(text, dest) {
      // toFile writes `<dir>/audio.mp3`; synth into OUTDIR then rename to the per-line name (sequential → safe).
      // rate lives in the SSML prosody options (passing raw <prosody> tags as input makes Edge return no audio).
      const { audioFilePath } = await tts.toFile(OUTDIR, xml(stripTags(text)), { rate: RATE })
      renameSync(audioFilePath, dest)
    },
    close() { tts.close() },
  }
}

async function elevenBackend() {
  const key = process.env.ELEVENLABS_API_KEY
  if (!key) throw new Error('ELEVENLABS_API_KEY not set — free tier: elevenlabs.io → Profile → API key (never commit it)')
  const voiceId = process.env.ELEVEN_VOICE_ID
  if (!voiceId) throw new Error('ELEVEN_VOICE_ID not set — pick a voice in the ElevenLabs library and copy its ID')
  const { ElevenLabsClient } = await import('@elevenlabs/elevenlabs-js')
  const modelId = process.env.ELEVEN_MODEL || 'eleven_v3' // most expressive; honours [audio tags] in the text
  const settings = {
    stability: Number(process.env.ELEVEN_STABILITY ?? 0.35),    // low = broad emotional range (Creative) → theatrical
    similarityBoost: Number(process.env.ELEVEN_SIMILARITY ?? 0.8),
    style: Number(process.env.ELEVEN_STYLE ?? 0.0),
    useSpeakerBoost: true,
    speed: Number(process.env.ELEVEN_SPEED ?? 0.7),             // 0.7-1.2 (0.7 = slowest); deliberate, clinical pace
  }
  const client = new ElevenLabsClient({ apiKey: key })
  return {
    label: `eleven voice=${voiceId} model=${modelId}`,
    async synth(text, dest) {
      // convert() returns the audio as an async-iterable stream of byte chunks; collect → write the mp3.
      const audio = await client.textToSpeech.convert(voiceId, {
        text: modelId === 'eleven_v3' ? text : stripTags(text),   // only v3 understands [audio tags]
        modelId, outputFormat: 'mp3_44100_128', voiceSettings: settings,
      })
      const chunks = []
      for await (const c of audio) chunks.push(c)
      writeFileSync(dest, Buffer.concat(chunks))
    },
    close() {},
  }
}

// ── driver (backend-agnostic) ───────────────────────────────────────────────────────────────────────
const lines = parseLines(readFileSync(CONFIG, 'utf8'))
const beats = Object.keys(lines)
const backend = BACKEND === 'eleven' ? await elevenBackend() : await edgeBackend()
console.log(`[${backend.label}] · ${beats.length} beats, ${beats.reduce((n, b) => n + lines[b].length, 0)} lines`)

// NON-DESTRUCTIVE: synth into a temp dir first; only wipe + swap in the existing clips once EVERY line
// succeeded. A mid-run failure (quota, network) thus leaves the previous audio + manifest intact (a bug
// once wiped all clips before failing on line 1 → silent scene). Temp is always cleaned at the start.
const TMP = join(OUTDIR, '.gen-tmp')
if (existsSync(TMP)) rmSync(TMP, { recursive: true, force: true })
mkdirSync(TMP, { recursive: true })

const beatsMap = {}
for (const beat of beats) {
  beatsMap[beat] = []
  for (let n = 0; n < lines[beat].length; n++) {
    const tmp = join(TMP, `${beat}_${n}.mp3`)
    await backend.synth(lines[beat][n], tmp)
    const ms = durationMs(tmp)
    beatsMap[beat].push(ms)
    console.log(`  ${beat}_${n}.mp3  ${(ms / 1000).toFixed(2)}s  "${lines[beat][n].slice(0, 48)}…"`)
  }
}
backend.close()

// all clips synthesized OK → NOW it's safe to replace the live set: drop the old mp3s, move the new ones in.
for (const f of readdirSync(OUTDIR).filter((f) => f.endsWith('.mp3'))) rmSync(join(OUTDIR, f))
for (const f of readdirSync(TMP).filter((f) => f.endsWith('.mp3'))) renameSync(join(TMP, f), join(OUTDIR, f))
rmSync(TMP, { recursive: true, force: true })

// `v` is a build stamp: the bridge appends it as ?v=<stamp> to every clip URL so CEF (which caches NUI
// assets by URL and won't refetch a same-named mp3 after a regen) is forced to fetch the new audio. Changes
// every run → no stale voice in-game without a client cache wipe. Date.now is fine here (plain dev script).
const manifest = { v: Date.now(), beats: beatsMap }
writeFileSync(join(OUTDIR, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n')
console.log(`wrote manifest.json (${beats.length} beats, v=${manifest.v})`)

// the line goes raw into the SSML template — escape XML metacharacters so apostrophes/ampersands are safe.
function xml(text) {
  return text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
}
