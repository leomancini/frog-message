#!/usr/bin/env python3
"""video-frames: pick the good still frames out of home videos, for a chat's photo album.

  video-frames.py <folder of videos> <folder for the frames> [--limit SECONDS] [--only TEXT] [--redo] [--dry]

every video under the first folder gets a folder of jpegs under the second, one frame for each
scene (and about one a minute inside a long scene), named "<video> home video – 0h12m34s.jpeg".
only good frames are kept: each is the sharpest, calmest moment of its scene (and then the
sharpest of the few frames right around it), and anything dark, washed out, blank (a blue
no-signal screen), tape static, blurred or in the middle of a camera move is passed over. a video whose folder already has frames is skipped unless --redo.

the videos are only ever read. the one thing it deletes is its own earlier frames, with --redo.

it needs ffmpeg. it reads the whole of each video once, at low resolution, to measure every
third of a second, then takes the chosen frames at full size.
"""
import os, re, subprocess, sys

FPS = 3            # how often a moment is measured
SCENE = 10.0       # scdet score that counts as a cut
MAX_SCENE = 60.0   # a longer scene is split, so a long shot still gives a frame now and then
MIN_SCENE = 3.0    # shorter than this is a flash between shots
MIN_GAP = 10.0     # never two frames closer than this
SAME_GAP = 150.0   # inside one unbroken, unchanged shot: at most one frame per this many seconds
EXT = re.compile(r'\.(mov|mp4|m4v|avi|mpg|mpeg|mkv|dv|wmv|3gp)$', re.I)


def measure(video, limit):
    """one dict per measured moment: t, brightness, spread, saturation, motion, blur, cut score"""
    cmd = ['ffmpeg', '-hide_banner', '-nostats', '-loglevel', 'error']
    if limit: cmd += ['-t', str(limit)]
    cmd += ['-i', video, '-an', '-vf', f'fps={FPS},scale=320:240,signalstats,blurdetect,scdet=threshold={SCENE},metadata=print:file=-', '-f', 'null', '-']
    out = subprocess.run(cmd, capture_output=True, text=True, errors='replace').stdout
    frames, cur = [], None
    for line in out.splitlines():
        if line.startswith('frame:'):
            m = re.search(r'pts_time:([\d.]+)', line)
            cur = {'t': float(m.group(1)) if m else 0.0}
            frames.append(cur)
        elif cur is not None and '=' in line:
            k, v = line.split('=', 1)
            k = k.replace('lavfi.signalstats.', '').replace('lavfi.', '')
            if k in ('YAVG', 'YLOW', 'YHIGH', 'UAVG', 'VAVG', 'SATAVG', 'YDIF', 'blur', 'scd.score', 'scd.mafd'):
                try: cur[k] = float(v)
                except ValueError: pass
    frames = [f for f in frames if 'YAVG' in f and 'blur' in f]
    for f in frames:
        if f['blur'] != f['blur']: f['blur'] = 99.0          # blurdetect answers nan for a blank frame: as blurred as can be
    return frames


def good(f, calm):
    """a frame worth keeping: lit, with some range to it, and no more going on than is usual for its scene"""
    if not 38 <= f['YAVG'] <= 215: return False                 # too dark, or blown out
    if f['YHIGH'] - f['YLOW'] < 70: return False                # flat: blank, fog, a no-signal screen
    if f.get('scd.mafd', 0) > min(20.0, calm): return False      # the picture is changing: a pan, a zoom, tape static
    return True


def choose(frames):
    if not frames: return []
    real = sorted(f['blur'] for f in frames if f['blur'] < 99 and f['YHIGH'] - f['YLOW'] >= 70) or [99.0]
    soft = real[int(len(real) * 0.8)]        # blurrier than four fifths of the tape's real picture: not a good frame
    # scenes: a cut starts a new one, and so does running past MAX_SCENE
    scenes, start, cut = [], 0, True
    for i in range(1, len(frames) + 1):
        end = i == len(frames)
        is_cut = not end and frames[i].get('scd.score', 0) >= SCENE
        too_long = not end and frames[i]['t'] - frames[start]['t'] >= MAX_SCENE
        if end or is_cut or too_long:
            scenes.append((start, i, cut))
            start, cut = i, is_cut
    picks = []
    for a, b, cut in scenes:
        if frames[b - 1]['t'] - frames[a]['t'] < MIN_SCENE: continue
        inner = range(a + FPS, b - FPS)          # not the first or last second: cuts and fades live there
        if not len(inner): continue
        calm = sorted(frames[i].get('scd.mafd', 0) for i in inner)[len(inner) // 2]     # the scene's usual amount of movement
        cands = [i for i in inner if good(frames[i], calm) and frames[i]['blur'] <= soft]
        if not cands: continue
        picks.append((min(cands, key=lambda i: (frames[i]['blur'], frames[i].get('scd.mafd', 0))), cut))
    kept, last, last_sig = [], None, None
    for i, cut in picks:
        f = frames[i]
        sig = (f['YAVG'], f.get('UAVG', 0), f.get('VAVG', 0), f.get('SATAVG', 0), f['YLOW'], f['YHIGH'])
        if last is not None:
            gap = f['t'] - frames[last]['t']
            if gap < MIN_GAP:
                if f['blur'] < frames[last]['blur']: kept[-1], last, last_sig = i, i, sig
                continue
            same = not cut and max(abs(x - y) for x, y in zip(sig, last_sig)) < 6      # the same shot, still going
            if same and gap < SAME_GAP: continue
        kept.append(i); last, last_sig = i, sig
    if not kept:        # a short clip with no scene long enough: still its one best frame, if it has a decent one
        ok = [i for i in range(len(frames)) if good(frames[i], 20.0)]
        if ok: kept = [min(ok, key=lambda i: (frames[i]['blur'], frames[i].get('scd.mafd', 0)))]
    return [frames[i] for i in kept]


def take(video, t, file):
    """the sharpest of the few full-size frames around t, written to file. motion blur comes and goes frame by frame"""
    tmp = os.path.join(os.environ.get('TMPDIR', '/tmp'), f'frame-{os.getpid()}')
    os.makedirs(tmp, exist_ok=True)
    for f in os.listdir(tmp): os.remove(os.path.join(tmp, f))
    r = subprocess.run(['ffmpeg', '-hide_banner', '-nostats', '-loglevel', 'error', '-y', '-ss', f'{max(0, t - 0.1):.3f}', '-i', video, '-frames:v', '7',
                        '-vf', 'scale=iw*sar:ih,setsar=1,blurdetect,metadata=print:file=-', '-q:v', '2', '-fps_mode', 'passthrough', os.path.join(tmp, '%d.jpg')], capture_output=True, text=True, errors='replace')
    blurs = [float(l.split('=', 1)[1]) for l in r.stdout.splitlines() if l.startswith('lavfi.blur=')]
    shots = sorted((f for f in os.listdir(tmp) if f.endswith('.jpg')), key=lambda f: int(f[:-4]))
    if not shots: return False
    best = shots[min(range(len(shots)), key=lambda i: blurs[i] if i < len(blurs) else 99)] if blurs else shots[len(shots) // 2]
    with open(os.path.join(tmp, best), 'rb') as a, open(file, 'wb') as b: b.write(a.read())
    for f in os.listdir(tmp): os.remove(os.path.join(tmp, f))
    return True


def stamp(t):
    t = int(t)
    return f'{t // 3600}h{t % 3600 // 60:02d}m{t % 60:02d}s'


def main():
    argv = sys.argv[1:]
    args = [a for i, a in enumerate(argv) if not a.startswith('--') and not (i and argv[i - 1] in ('--limit', '--only'))]
    if len(args) != 2: sys.exit(__doc__)
    src, dst = (os.path.abspath(os.path.expanduser(a)) for a in args)
    flag = lambda n: n in sys.argv
    val = lambda n: sys.argv[sys.argv.index(n) + 1] if n in sys.argv else None
    limit, only = val('--limit'), val('--only')
    if dst == src or src.startswith(dst + os.sep): sys.exit('the folder for the frames must not be the folder of videos, or hold it. nothing was done.')
    videos = sorted(os.path.join(d, f) for d, _, fs in os.walk(src, followlinks=True) for f in fs if EXT.search(f) and not os.path.abspath(d).startswith(dst))
    total = 0
    for v in videos:
        rel = os.path.relpath(v, src)
        if only and only.lower() not in rel.lower(): continue
        base = os.path.splitext(os.path.basename(v))[0]
        # a camera's own file names (MVI_0150) say nothing: put the folder in front
        name = base if re.search(r'(19|20)\d\d', base) else f'{os.path.basename(os.path.dirname(v))} {base}'
        out = os.path.join(dst, name)
        if os.path.isdir(out) and any(f.endswith('.jpeg') for f in os.listdir(out)) and not flag('--redo'):
            print(f'{rel}: already has frames, skipped', flush=True); continue
        frames = measure(v, limit)
        picks = choose(frames)
        print(f'{rel}: {len(frames)} moments measured, {len(picks)} frames chosen', flush=True)
        if flag('--dry') or not picks: continue
        os.makedirs(out, exist_ok=True)
        for f in os.listdir(out):                    # --redo: the frames chosen last time go first
            if f.startswith(f'{name} home video – ') and f.endswith('.jpeg'): os.remove(os.path.join(out, f))     # only ever its own frames
        for f in picks:
            file = os.path.join(out, f'{name} home video – {stamp(f["t"])}.jpeg')
            if take(v, f['t'], file): total += 1
    print(f'{total} frames written under {dst}', flush=True)


if __name__ == '__main__':
    main()
