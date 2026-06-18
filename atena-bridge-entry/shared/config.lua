-- atena-bridge-entry — PRESENTATION config (bridge-owned tunables; standalone-resource.md §2.1: all text
-- lives in the bridge, never in std-entry). The guide is the CLINIC DOCTOR — a human who re-sleeved the
-- player, not an AI — one line per beat, shown as a typewriter subtitle.
-- LANGUAGE: English for now (the dev voice is an English-native premade, so English = no accent mismatch +
-- canonical Altered Carbon terms "stack"/"sleeve"). The Italian pass comes once a native IT voice is on a
-- paid plan. Script reference: .claude/docs/specs/2026-06-14-entry-screenplay.md.
Bridge = Bridge or {}

-- The doctor's lines per std-entry beat (keyed by phase). Each beat is a SEQUENCE of lines the bridge types
-- out one after another. The string is the SPOKEN text written for Eleven v3: inline audio tags in [brackets]
-- (delivery hints: [softly], [sighs], …) at emotional beats, ellipses "..." for pauses (v3 has no SSML break),
-- punctuation for rhythm. The voice generator (tools/gen-voice.mjs) synthesizes it RAW; the subtitle strips the
-- [tags] (scene.lua) so they never show on screen — single source, no drift. Keep tags sparse: v3 can get
-- unstable with many tags on a short fragment, so lines are written to flow with enough context to perform.
Bridge.lines = {
    needlecast = {
        '[softly] Don\'t open your eyes yet.',
        'I\'m a doctor. Can you hear me? ...Good. Stay with me.',
        'Your cortical stack made it through. That\'s the only part of you that truly matters.',
        'Everything you were — your memories, the voice in your head — it\'s all in there. And I have it.',
        '[gently] I\'m putting you back together... in a new body. Hold on. The dissonance is normal.',
    },
    -- awakening = FIRST PERSON: she's a voice over you while you open your eyes and look at your new hands.
    awakening = {
        '[gently] There you are. Breathe.',
        'I know it hurts. The first breath in a new sleeve always hurts.',
    },
    -- doctor_in = she walks in and reveals herself (the voice gets a face).
    doctor_in = {
        'Look at me. ...I\'m the one who rebuilt you.',
        'I work here, at the clinic. From now on... I\'ll guide you.',
    },
    world = {
        'Let me tell you where you are. And what you\'ve become.',
        'Here, no one really dies anymore. Not for good.',
        'The body is just a container — a sleeve. It wears out, it breaks... it gets replaced.',
        'But you are not the body. You\'re the stack — a chip at the base of your skull, where your mind lives.',
        'As long as the stack survives, you go on. Another body, another life. As many as it takes.',
        '[sighs] Death has become a technical problem. A cost. For some... a luxury.',
        'Out there is a city that learned to live this way.',
        'The rich who never die. The poor who simply do — because a sleeve costs money.',
        'Remember this: the body you wear tells the world who you can afford to be.',
    },
    -- gender = INTERACTIVE: she asks, then the bridge overlays the man/woman choice (the beat waits for it).
    gender = {
        'Before we go further... I need to know.',
        'What body do you want to come back in? [softly] Choose.',
    },
    -- sleeve = INTERACTIVE bay: she presents the bodies; the bridge cycles ONE preview ped through the presets.
    sleeve = {
        'Here is what we can give you. A body to wear.',
        'Take your time... [softly] look at each one. When it feels right — choose it.',
    },
    -- resleeve = the transfer: she locks your stack into the chosen body; a flash, and it's yours.
    resleeve = {
        'Hold still. [softly] This will only take a moment.',
        'There. ...This face, this body — they are yours now.',
    },
    rules = {
        'Three things, before I let you go.',
        'One: your stack is sacred. Protect it. Destroy that, and not even I can bring you back.',
        'Two: out there, the city\'s rules apply — not yours. Learn them fast.',
        'Three: if you lose yourself, if the memory falters... come back to me. You\'ll find me here.',
        'The rest, you\'ll learn on your own. Like everyone does.',
    },
    reveal = {
        'The sleeve is ready. The stack is stable.',
        '[gently] Welcome to your second life.',
        'Now get up. And go live it.',
    },
}

-- INTERACTIVE beats wait for a player CHOICE (not the voice clock): after the lines are spoken the bridge
-- shows the choice NUI and does NOT auto-advance — the server advances when the choice intent lands.
Bridge.interactive = { gender = true, sleeve = true }
-- Gender → freemode model the REAL spawn uses (bridge injects it via atena setModel on resleeveComplete).
Bridge.sleeveModel = { m = 'mp_m_freemode_01', f = 'mp_f_freemode_01' }

-- Typewriter speed: ms per character (lower = faster typing) + whether each character ticks a beep.
Bridge.typeSpeedMs = 58
Bridge.beep        = true

-- Ambience bed loudness (0 = silent, 1 = full). The NUI synthesizes the hum/heartbeat/tinnitus and sums them
-- through one master gain set to this. Lower it if the digital hum crackles over MNEME's voice.
Bridge.ambienceVolume = 0.4

-- Where the entry sequence deposits the player when it ends (overrides atena's default spawn, which would
-- otherwise drop them wherever the server is configured). PLACEHOLDER central-LS coords — re-point to the
-- re-sleeving clinic exit once that set is blocked in. The chosen sleeve drives this in a later phase.
Bridge.spawn = { x = 215.0, y = -810.0, z = 30.7, heading = 145.0 }
