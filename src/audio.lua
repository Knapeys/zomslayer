-- Procedural audio: every sound is calculated at load time, no files are used.
--
-- A "signal" is a function that takes the time t in seconds and returns a sample
-- between about -1 and 1. Small signals are combined by higher-order functions:
-- each of them takes signals and returns a new one as a closure. Oscillators and
-- filters keep their state in upvalues, so a signal must be read in time order.

local SAMPLE_RATE = 44100
local FADE_OUT_TIME = 0.005 -- avoids a click at the end of a sound
local ATTACK_TIME = 0.002   -- avoids a click at the start of a sound

local MUSIC_VOLUME = 0.3
local MUSIC_BEATS_PER_MINUTE = 138
local MUSIC_STIM_PITCH = 1.12

local exp, sin, pi, floor = math.exp, math.sin, math.pi, math.floor

---------------------------------------------------------------------------
-- Building blocks
---------------------------------------------------------------------------

-- Wave shapes. phase runs from 0 to 1 during one cycle.
local function sine(phase) return sin(phase * 2 * pi) end
local function square(phase) return phase < 0.5 and 1 or -1 end
local function saw(phase) return phase * 2 - 1 end

-- Parameters such as a frequency may be a number or a function of time.
local function asFunction(value)
    if type(value) == "function" then return value end
    return function() return value end
end

-- Value that slides from one number to another and then stays there.
local function slide(from, to, duration)
    return function(t)
        if t >= duration then return to end
        return from * (to / from) ^ (t / duration)
    end
end

-- Adding up the phase step by step keeps the wave smooth while its pitch changes.
local function oscillator(shape, frequency)
    local frequencyAt = asFunction(frequency)
    local phase = 0
    return function(t)
        phase = (phase + frequencyAt(t) / SAMPLE_RATE) % 1
        return shape(phase)
    end
end

local function noise()
    return function() return love.math.random() * 2 - 1 end
end

-- One-pole low-pass filter: the output follows the input with a delay, which
-- removes everything that changes faster than the cutoff frequency.
local function lowPass(signal, cutoff)
    local cutoffAt = asFunction(cutoff)
    local output = 0
    return function(t)
        local follow = 1 - exp(-2 * pi * cutoffAt(t) / SAMPLE_RATE)
        output = output + follow * (signal(t) - output)
        return output
    end
end

-- Keeps only the part of a signal between two frequencies.
local function bandPass(signal, lowCutoff, highCutoff)
    local limited = lowPass(signal, highCutoff)
    local current = 0
    local lowPart = lowPass(function() return current end, lowCutoff)
    return function(t)
        current = limited(t)
        return current - lowPart(t) -- removing the low part leaves the high part
    end
end

-- Volume envelope: very short attack, then an exponential decay.
local function decay(signal, rate)
    return function(t)
        return signal(t) * math.min(1, t / ATTACK_TIME) * exp(-rate * t)
    end
end

-- Soft clipping. More drive gives a louder, rougher sound.
local function distort(signal, drive)
    return function(t)
        local sample = signal(t) * drive
        return sample / (1 + math.abs(sample))
    end
end

local function gain(signal, factor)
    return function(t) return signal(t) * factor end
end

local function delay(signal, startTime)
    return function(t)
        return t < startTime and 0 or signal(t - startTime)
    end
end

local function mix(...)
    local signals = { ... }
    return function(t)
        local sum = 0
        for i = 1, #signals do sum = sum + signals[i](t) end
        return sum
    end
end

-- Step sequencer: plays one entry of steps per stepTime and repeats the list.
-- voice(step) returns the signal of a note. false is a rest: the last note rings on.
local function sequence(steps, stepTime, voice)
    local current, startTime, lastStep
    return function(t)
        local step = floor(t / stepTime + 1e-6)
        if step ~= lastStep then
            lastStep = step
            local value = steps[step % #steps + 1]
            if value then current, startTime = voice(value), step * stepTime end
        end
        return current and current(math.max(0, t - startTime)) or 0
    end
end

-- Short metallic click, used for all mechanical gun parts
local function click(frequency)
    return decay(mix(
        oscillator(square, frequency),
        oscillator(sine, frequency * 2.76), -- inharmonic overtone: sounds like metal
        gain(noise(), 0.6)), 90)
end

-- One stroke of the shotgun pump: a very short burst of filtered noise. It has
-- no oscillator at all, so it sounds like scraping metal and not like a tone.
local RACK_TIME = 0.04
local function rack(lowCutoff, highCutoff)
    -- Filtering twice removes the deep part of the noise more thoroughly.
    local scrape = bandPass(bandPass(noise(), lowCutoff, highCutoff), lowCutoff, highCutoff)
    local burst = decay(scrape, 70)
    return function(t)
        return t < RACK_TIME and burst(t) or 0
    end
end

---------------------------------------------------------------------------
-- Sound effects
---------------------------------------------------------------------------

-- create: returns the signal, duration: length in seconds
-- volume: peak volume, voices: how many copies can play at the same time
-- pitchJitter: random pitch change, so repeated sounds do not seem mechanical
-- minGap: shortest time between two starts, e.g. for 6 pellets hitting at once
local SOUNDS = {
    pistol = { duration = 0.24, volume = 0.5, voices = 4, pitchJitter = 0.04, create = function()
        return distort(mix(
            decay(lowPass(noise(), slide(9000, 900, 0.1)), 26),
            decay(oscillator(square, slide(420, 70, 0.07)), 32)), 2)
    end },

    shotgun = { duration = 0.62, volume = 0.8, voices = 2, pitchJitter = 0.04, create = function()
        return mix(
            distort(mix(
                decay(lowPass(noise(), slide(6000, 250, 0.3)), 9),
                gain(decay(oscillator(sine, slide(150, 36, 0.25)), 8), 1.4)), 3),
            gain(delay(rack(4500, 11000), 0.34), 1.4), -- pump back: sharp
            gain(delay(rack(1800, 4500), 0.46), 2.2))  -- pump forward: slightly deeper
    end },

    smg = { duration = 0.13, volume = 0.32, voices = 6, pitchJitter = 0.06, create = function()
        return distort(mix(
            decay(lowPass(noise(), slide(4500, 700, 0.06)), 42),
            decay(oscillator(sine, slide(230, 65, 0.06)), 34)), 2)
    end },

    -- The reload has two parts: magazine out at the start, magazine in at the end.
    reload = { duration = 0.22, volume = 0.35, voices = 1, pitchJitter = 0.03, create = function()
        return mix(click(950), gain(delay(click(620), 0.08), 0.8))
    end },

    reload_done = { duration = 0.26, volume = 0.4, voices = 1, pitchJitter = 0.03, create = function()
        return mix(
            decay(oscillator(sine, slide(220, 90, 0.05)), 45), -- magazine hits the gun
            gain(click(520), 0.8),
            delay(click(1250), 0.11)) -- slide snaps back
    end },

    empty = { duration = 0.06, volume = 0.25, voices = 1, pitchJitter = 0.02, minGap = 0.3, create = function()
        return click(2300)
    end },

    zombie_hit = { duration = 0.16, volume = 0.4, voices = 5, pitchJitter = 0.15, minGap = 0.04, create = function()
        return mix(
            decay(lowPass(noise(), 800), 28),
            gain(decay(oscillator(sine, slide(170, 60, 0.08)), 26), 0.6))
    end },

    -- The quickly changing filter frequency makes the noise sound wet.
    zombie_death = { duration = 0.55, volume = 0.5, voices = 4, pitchJitter = 0.12, minGap = 0.04, create = function()
        local function gurgle(t) return 650 + 450 * sin(2 * pi * 24 * t) end
        return distort(mix(
            decay(lowPass(noise(), gurgle), 7),
            gain(decay(oscillator(sine, slide(120, 32, 0.3)), 8), 0.8),
            gain(decay(lowPass(oscillator(saw, slide(95, 40, 0.4)), 500), 6), 0.4)), 3)
    end },

    player_hurt = { duration = 0.4, volume = 0.6, voices = 2, pitchJitter = 0.03, create = function()
        return mix(
            distort(decay(oscillator(sine, slide(190, 45, 0.15)), 11), 4),
            gain(decay(lowPass(oscillator(square, slide(340, 250, 0.3)), 1200), 9), 0.5)) -- warning tone
    end },

    pickup = { duration = 0.36, volume = 0.35, voices = 2, pitchJitter = 0, create = function()
        local function note(semitone)
            return decay(lowPass(oscillator(square, 523 * 2 ^ (semitone / 12)), 3500), 12)
        end
        return sequence({ 0, 4, 7, 12, false, false }, 0.06, note)
    end },

    stim = { duration = 0.9, volume = 0.5, voices = 1, pitchJitter = 0, create = function()
        local rise = slide(90, 720, 0.7)
        local function fifthAbove(t) return rise(t) * 1.5 end
        local function pulse(t) return 0.65 + 0.35 * sin(2 * pi * 18 * t) end
        local power = distort(mix(oscillator(saw, rise), oscillator(square, fifthAbove)), 3)
        return lowPass(function(t) return power(t) * pulse(t) * math.min(1, t * 6) end, slide(600, 6000, 0.7))
    end },
}

---------------------------------------------------------------------------
-- Music
---------------------------------------------------------------------------

local BASS_NOTE = 82.41 -- E2 in Hz
local BEATS_PER_BAR = 4
local STEPS_PER_BEAT = 4
local _ = false -- a rest

-- 8 bars with 16 steps. The numbers are semitones above the bass note. The low
-- root note is repeated between the melody notes, as in fast metal riffs.
local RIFF = {
    0, 0, _, 0, 7, 0, 0, 6,   0, 0, 3, _, 5, 3, 1, _,
    0, 0, _, 0, 7, 0, 0, 6,   0, 0, 8, _, 7, 6, 3, _,
    0, 0, _, 0, 7, 0, 0, 6,   0, 0, 3, _, 5, 3, 1, _,
    0, 0, _, 0, 10, 0, 0, 8,  0, 7, _, 6, _, 3, 1, _,
    5, 5, _, 5, 12, 5, 5, 11, 5, 5, 8, _, 10, 8, 6, _,
    3, 3, _, 3, 10, 3, 3, 9,  3, 3, 6, _, 8, 6, 4, _,
    0, 0, _, 0, 7, 0, 0, 6,   0, 0, 3, _, 5, 3, 1, _,
    0, _, 0, 1, _, 1, 3, _,   6, _, 6, 7, 6, 3, 2, 1,
}
local KICK = { 1, _, _, 1, _, _, 1, _, 1, _, _, 1, _, _, 1, _ }
local SNARE = { _, _, _, _, 1, _, _, _, _, _, _, _, 1, _, _, _ }
local HIHAT = { 1, _, 1, _ }

-- Two slightly detuned oscillators through a closing filter, like a muted guitar
local function bassVoice(semitone)
    local frequency = BASS_NOTE * 2 ^ (semitone / 12)
    local strings = mix(oscillator(saw, frequency), oscillator(square, frequency * 1.006),
        oscillator(saw, frequency / 2))
    return decay(lowPass(distort(strings, 4), slide(2600, 500, 0.16)), 6)
end

local function kickVoice()
    return decay(oscillator(sine, slide(160, 45, 0.08)), 14)
end

local function snareVoice()
    return decay(mix(lowPass(noise(), 5000), gain(oscillator(sine, slide(240, 160, 0.05)), 0.6)), 20)
end

local function hihatVoice()
    return decay(noise(), 70)
end

local function createMusic()
    local stepTime = 60 / MUSIC_BEATS_PER_MINUTE / STEPS_PER_BEAT
    local signal = mix(
        gain(sequence(RIFF, stepTime, bassVoice), 0.7),
        gain(sequence(KICK, stepTime, kickVoice), 0.9),
        gain(sequence(SNARE, stepTime, snareVoice), 0.45),
        gain(sequence(HIHAT, stepTime, hihatVoice), 0.12))
    return signal, #RIFF * stepTime
end

---------------------------------------------------------------------------
-- Rendering
---------------------------------------------------------------------------

-- Calculates all samples of a signal and scales them to the full volume range.
local function render(signal, duration, fadeOutTime)
    local count = floor(duration * SAMPLE_RATE + 0.5)
    local data = love.sound.newSoundData(count, SAMPLE_RATE, 16, 1)
    local samples, peak = {}, 0
    for i = 0, count - 1 do
        local fade = fadeOutTime > 0 and math.min(1, (count - 1 - i) / SAMPLE_RATE / fadeOutTime) or 1
        samples[i] = signal(i / SAMPLE_RATE) * fade
        peak = math.max(peak, math.abs(samples[i]))
    end
    for i = 0, count - 1 do data:setSample(i, samples[i] / peak) end
    return data
end

---------------------------------------------------------------------------
-- Playback
---------------------------------------------------------------------------

local Audio = {}

local pools = {} -- sound name -> { sources = {...}, next = index, lastStart = time }
local music
local muted = false

-- A Source can only play once at a time. Each sound therefore gets a few clones,
-- which share the same sample data and are used in turns.
local function createPool(sound)
    local source = love.audio.newSource(render(sound.create(), sound.duration, FADE_OUT_TIME))
    source:setVolume(sound.volume)
    local sources = { source }
    for i = 2, sound.voices do sources[i] = source:clone() end
    return { sources = sources, next = 1, lastStart = -math.huge }
end

function Audio.load()
    for name, sound in pairs(SOUNDS) do pools[name] = createPool(sound) end

    local signal, duration = createMusic()
    music = love.audio.newSource(render(signal, duration, 0)) -- no fade: it has to loop
    music:setVolume(MUSIC_VOLUME)
    music:setLooping(true)
    music:play()
end

-- Plays a sound effect. pitch is optional: below 1 is deeper and longer.
function Audio.play(name, pitch)
    local sound, pool = SOUNDS[name], pools[name]
    local now = love.timer.getTime()
    if now - pool.lastStart < (sound.minGap or 0) then return end
    pool.lastStart = now

    local source = pool.sources[pool.next]
    pool.next = pool.next % #pool.sources + 1
    source:stop() -- if all voices are busy, the oldest one is restarted
    source:setPitch((pitch or 1) * (1 + (love.math.random() * 2 - 1) * sound.pitchJitter))
    source:play()
end

-- The music is faster and higher while the Combat Stim is active.
function Audio.setMusicBoost(isBoosted)
    local pitch = isBoosted and MUSIC_STIM_PITCH or 1
    if music:getPitch() ~= pitch then music:setPitch(pitch) end
end

function Audio.toggleMute()
    muted = not muted
    love.audio.setVolume(muted and 0 or 1)
end

function Audio.isMuted()
    return muted
end

return Audio
