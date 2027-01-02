// Tresse — moteur. Les oscillateurs sont ceux de Plaits (Emilie Gillet, MIT), dans upstream/, sans modification.
#if defined(__x86_64__)
#include <xmmintrin.h>
#endif
#include "CTresse.h"
#include "arp.h"
#include "CLink.h"

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstring>
#include <vector>

#include "plaits/dsp/voice.h"
#include "rings/dsp/fx/reverb.h"

const float tr_lfo_steps[TR_LFO_RATES] = {256, 128, 64, 32, 16, 12, 8, 6, 4, 3, 2, 1, 0.5f};
const float tr_stutter_steps[TR_STUTTERS] = {0, 2, 1, 2 / 3.f, 0.5f, 1 / 3.f, 0.25f, 0.125f};
const int tr_wav_cuts[TR_WAV_CUTS] = {1, 2, 4, 8, 16, 32};
const float tr_dly_steps[TR_DLY_TIMES] = {0.5f, 2 / 3.f, 1, 4 / 3.f, 1.5f, 2, 8 / 3.f, 3, 4, 6, 8};

static float chance(int turn, int track, int which) {       // -1 à 1
    uint32_t h = uint32_t(turn) * 2654435761u ^ uint32_t(track * 2 + which + 1) * 2246822519u;
    h ^= h >> 15; h *= 2246822519u; h ^= h >> 13; h *= 3266489917u; h ^= h >> 16;
    return float(h >> 8) / 8388607.5f - 1;
}
float tr_lfo(int shape, int turn, double x, int track, int which) {
    switch (shape) {
        case 1: return float(x < 0.25 ? 4 * x : x < 0.75 ? 2 - 4 * x : 4 * x - 4);
        case 2: return float(2 * x - 1);
        case 3: return float(1 - 2 * x);
        case 4: return x < 0.5 ? 1 : -1;
        case 5: return chance(turn, track, which);
        case 6: { float a = chance(turn, track, which), b = chance(turn + 1, track, which); return a + (b - a) * float(0.5 - 0.5 * std::cos(M_PI * x)); }
        default: return float(std::sin(2 * M_PI * x));
    }
}

namespace {

const int B = int(plaits::kBlockSize);
const float SR = 48000.f;
// Plaits compte sur l'horloge réelle du module, 47 872 Hz : à 48 kHz il jouerait 4,6 centièmes trop haut.
const float kTuning = -12.f * std::log2(48000.f / plaits::kCorrectedSampleRate);
const int kTakeLead = 60;               // échantillons entre l'ordre et le premier son : la prise commence sur l'attaque
const int kLead = 6;                    // blocs entre l'ordre et l'attaque : Plaits retarde son TRIG d'autant

template <typename T, uint32_t N> struct Ring {     // un seul qui écrit, un seul qui lit
    T d[N];
    std::atomic<uint32_t> w{0}, r{0};
    bool push(const T &v) {
        uint32_t a = w.load(std::memory_order_relaxed);
        if (a - r.load(std::memory_order_acquire) >= N) return false;
        d[a % N] = v;
        w.store(a + 1, std::memory_order_release);
        return true;
    }
    bool pop(T &v) {
        uint32_t a = r.load(std::memory_order_relaxed);
        if (a == w.load(std::memory_order_acquire)) return false;
        v = d[a % N];
        r.store(a + 1, std::memory_order_release);
        return true;
    }
    void clear() { w = 0; r = 0; }
};

enum Kind : uint8_t { SET, GLOBAL, STEP, LENGTH, PLAY, REC, PATTERN, NOTE, TAKE, TAKE_END, TASTE, ARP, ARPSTEP, MIDI_MODE, REALTIME, LINK, HOLD, SONG_PART, SONG_SET, SONG_GO, SONG_MOVED, SCALE, MOTION, MOTION_LENGTH, TOUCH, CHORDAL, AIM, RIDE, RIDE_LENGTH, RIDE_TOUCH, WAV, HAND, PLAN, TWIN, SONG_SPAN };
struct Cmd { Kind kind; int16_t a, b, c; float f; tr_step s; double host = 0; struct Wave *wave = nullptr; };

/// Un WAV, et de quoi le lire. Deux têtes : la nouvelle part d'un coup, l'ancienne s'efface dessous.
/// `hit` : où commence chaque attaque, dans l'ordre. `sum` : l'énergie depuis le début, tous les 16 échantillons.
struct Wave {
    uint32_t n; float *d; uint32_t hits = 0, *hit = nullptr; double *sum = nullptr;
    /// La puissance des 20 ms qui précèdent, sans remonter plus haut que `floor`.
    double power(double at, double floor) const {
        int z = std::max(0, std::min(int(n / 16), int(at / 16))), a = std::max({0, std::min(z - 6, int(std::ceil(std::max(0.0, floor) / 16))), z - 60});
        return z > a ? (sum[z] - sum[a]) / (z - a) + 1e-9 : 1e-9;
    }
};
/// Un morceau lu à la vitesse de la note ; il se tait avant `stop`, l'attaque suivante.
struct Grain { double at, stop; float gain; };
/// Un grain d'un nuage ; `len` à 0 : la place est libre.
struct Speck { double at, rate; float age, len; };
/// CALÉ : `rel` avance avec le tempo, et les morceaux se relaient dessous. `mix` va de 0 à 1 pendant le relais, `like` dit si les deux se ressemblent.
struct Head { double rel, from, span, len; float vol, env, fade; int age; bool on, dying; int mode; bool back; Grain g, old; float mix, step, like; int left; uint32_t seed; Speck s[TR_SPECKS]; };
struct Deck {
    Head h[2]; float bend;
    void clear() { std::memset(static_cast<void *>(this), 0, sizeof *this); }
    void start(double from, double span, float vol, uint32_t seed) { h[1] = h[0]; h[1].dying = true; h[0] = Head{0, from, span, 0, vol, 1, 1, 0, span > 1, false, 0, false, {}, {}, 1, 0, 0, 0, seed * 2654435761u | 1, {}}; bend = 1; }
    bool quiet() const { return !h[0].on && !h[1].on; }
};
/// Un point du fichier, entre quatre échantillons ; rien au-delà des bords.
static float peek(const Wave &w, double at) {
    double f = std::floor(at); int64_t i = int64_t(f); float t = float(at - f);
    auto g = [&](int64_t j) { return j >= 0 && j < int64_t(w.n) ? w.d[j] : 0.f; };
    float a = g(i - 1), b = g(i), c = g(i + 1), d = g(i + 2), p = (c - a) * 0.5f, q = a - 2.5f * b + 2 * c - 0.5f * d, r = (d - a) * 0.5f + 1.5f * (b - c);
    return ((r * t + q) * t + p) * t + b;
}
/// Les attaques d'un WAV : là où l'énergie, ou celle des aigus, quadruple d'un coup.
static void listen(Wave &w) {
    w.sum = new double[w.n / 16 + 1]; w.sum[0] = 0;
    for (uint32_t i = 0; i < w.n / 16; i++) { double s = 0; for (int j = 0; j < 16; j++) s += double(w.d[i * 16 + j]) * w.d[i * 16 + j]; w.sum[i + 1] = w.sum[i] + s; }
    const int H = 64, F = 4, P = 16;    // un pas de 1,3 ms ; 5 ms après, 21 ms avant
    int n = int(w.n / H); if (n < F + 1) return;
    std::vector<double> e[2]; double top[2] = {1e-9, 1e-9};
    for (int b = 0; b < 2; b++) {
        e[b].assign(n + 1, 0);
        for (int i = 0; i < n; i++) { double s = 0; for (int j = i * H; j < (i + 1) * H; j++) { double v = b ? w.d[j] - (j ? w.d[j - 1] : 0) : w.d[j]; s += v * v; } top[b] = std::max(top[b], s); e[b][i + 1] = e[b][i] + s; }
    }
    auto rise = [&](int i) {
        double best = 0;
        for (int b = 0; b < 2; b++) {
            double now = (e[b][std::min(n, i + F)] - e[b][i]) / F, was = (e[b][i] - e[b][std::max(0, i - P)]) / P;
            if (now > top[b] * 1e-3) best = std::max(best, now / (was + top[b] * 1e-5));
        }
        return best;
    };
    std::vector<double> up(n); for (int i = 0; i < n; i++) up[i] = rise(i);
    std::vector<uint32_t> at;
    for (int i = 1; i < n; i++) {
        if (up[i] < 4) continue;
        bool peak = true; for (int j = std::max(0, i - 12); j <= std::min(n - 1, i + 12) && peak; j++) peak = j < i ? up[j] < up[i] : up[j] <= up[i];
        if (!peak) continue;
        // le premier échantillon qui compte
        int from = i * H, end = std::min(int(w.n), from + F * H); float m = 0, before = 0;
        for (int j = from; j < end; j++) m = std::max(m, std::fabs(w.d[j]));
        for (int j = std::max(0, from - H); j < from; j++) before = std::max(before, std::fabs(w.d[j]));
        int a = from; while (a < end && std::fabs(w.d[a]) < std::max(m * 0.15f, std::min(before * 1.2f, m * 0.8f))) a++;
        a = std::max(0, a - 24);
        if (at.empty() || a > int(at.back()) + 1900) at.push_back(uint32_t(a));
    }
    w.hits = uint32_t(at.size()); w.hit = w.hits ? new uint32_t[w.hits] : nullptr; std::copy(at.begin(), at.end(), w.hit);
}

/// Un bloc d'un WAV CALÉ : l'heure avance de `pace` échantillons du fichier, la hauteur reste celle de `speed`.
/// Un morceau dure 50 ms ; le suivant part là où l'onde ressemble le plus à la suite du précédent, ou pile sur une attaque.
static void stretch(const Wave &w, Head &h, double pace, double speed, bool hold, bool gate, float size, float decay, bool back, float *out, float *aux) {
    const int kLong = 2400, kJoin = 600, kSnap = 24, kReach = 576; const double never = 1e18;
    bool held = hold && (gate || h.age < 6 * B), loop = held && !h.dying; float gain = 0;
    auto fit = [&] { h.len = std::min(h.span, std::max(480.0, h.span * size)); };
    if (h.len <= 0) fit();
    if (!h.dying && h.left >= 0 && back != h.back) h.left = 0;
    auto put = [&](double q) { return h.back ? 2 * h.from + h.len - 1 - q : q; };      // à l'envers, tout se lit depuis la fin
    auto next = [&](double q) { if (h.back || !w.hits) return never; const uint32_t *b = w.hit, *z = b + w.hits, *p = std::upper_bound(b, z, uint32_t(std::max(0.0, q))); return p == z ? never : double(*p); };
    auto last = [&](double q) { if (h.back || !w.hits || q < 0) return -never; const uint32_t *b = w.hit, *p = std::upper_bound(b, b + w.hits, uint32_t(q)); return p == b ? -never : double(p[-1]); };
    // un morceau en avance ou en retard sur l'heure prend la force qu'a le fichier à cette heure-là ; l'attaque, elle, passe intacte
    auto fair = [&](double at, double now) { if (h.back || std::fabs(at - now) < 2 * speed) return 1.f; double f = last(now); if (now - f < 480) return 1.f; return float(std::min(1.5, std::sqrt(w.power(now, f) / w.power(at, f)))); };
    auto go = [&](double at, double stop, int join, float like) { h.old = h.g; h.g = {at, stop, fair(at, h.from + h.rel)}; gain = 0; h.mix = 0; h.step = 1.f / join; h.like = like; h.left = kLong; };
    auto say = [&](const Grain &g, double now) { double room = (g.stop - g.at) / speed; return (room <= 0 ? 0.f : g.at - now < 2 * speed ? 1.f : std::min(1.f, float(room) / 96)) * g.gain * peek(w, put(g.at)); };
    if (h.left < 0) { h.back = back; h.g = h.old = {h.from + h.rel, next(h.from + h.rel), 1}; h.mix = 1; h.left = kLong; }
    gain = h.dying ? 0 : (fair(h.g.at, h.from + h.rel) - h.g.gain) / 64;
    float e1 = held || (!hold && decay > 0.995f) ? h.env : h.env * std::exp(-float(B) / SR / (hold ? 0.01f * std::pow(100.f, decay) : 0.02f * std::pow(200.f, decay)));
    for (int i = 0; i < B; i++) {
        double now = h.from + h.rel;
        if (h.rel >= h.len) {
            if (!loop) { h.on = false; break; }
            h.rel = std::fmod(h.rel, h.len); fit(); if (h.rel >= h.len) h.rel = 0;
            now = h.from + h.rel; h.back = back; go(now, next(now), 144, 0);
        } else if (!h.dying && now >= h.g.stop) {       // l'heure atteint l'attaque : elle part, nette
            if (std::fabs(h.g.at - now) < 2 * speed) { h.g.stop = next(now); h.left = kLong; } else go(last(now), next(now), kSnap, 0);
        } else if (!h.dying && h.left <= 0 && h.mix >= 1) {
            h.back = back;
            double stop = next(now), floor = last(now), wall = std::min(stop, h.from + h.len);
            // assez de matière devant lui pour durer jusqu'au prochain, ou jusqu'à ce que l'heure arrive au mur
            double want = std::min(now, wall - speed * std::min(double(kLong + kJoin), (wall - now) / pace));
            bool tight = wall - floor < 960 + (kLong + kJoin) * speed;
            want = std::max(want, std::max(h.from, floor + 960));         // jamais l'attaque deux fois
            if (tight && h.g.at < stop && h.g.stop == stop) h.left = kLong / 4;     // trop serré entre deux attaques : le morceau en cours va jusqu'au bout
            else {
                // à quel endroit, autour de là, l'onde prolonge-t-elle le mieux ce qui joue ?
                const int N = 128, R = kReach / 4; float a[N], b[N + 2 * R + 1]; double power = 1e-9;
                for (int j = 0; j < N; j++) { double q = put(h.g.at + j * 4 * speed); int64_t k = int64_t(q); a[j] = k >= 0 && k < int64_t(w.n) ? w.d[k] : 0; power += a[j] * a[j]; }
                for (int j = 0; j < N + 2 * R + 1; j++) { double q = put(want + (j - R) * 4 * speed); int64_t k = int64_t(q); b[j] = k >= 0 && k < int64_t(w.n) ? w.d[k] : 0; }
                double e = 1e-9; for (int j = 0; j < N; j++) e += b[j] * b[j];
                float best = -2; int pick = R;
                for (int o = 0; o <= 2 * R; o++) {
                    float s = 0; for (int j = 0; j < N; j++) s += a[j] * b[o + j];
                    float c = float(s / std::sqrt(power * std::max(1e-9, e))) - 1e-4f * std::abs(o - R) / R;
                    if (c > best) { best = c; pick = o; }
                    e += double(b[o + N]) * b[o + N] * (o < 2 * R) - double(b[o]) * b[o];
                }
                double at = want + (pick - R) * 4 * speed;
                // puis à l'échantillon près, et entre deux
                float c[11]; int top = 0;
                for (int o = 0; o < 11; o++) { float s = 0, p = 1e-9f; for (int j = 0; j < 256; j++) { float u = peek(w, put(h.g.at + j * 2 * speed)), v = peek(w, put(at + (o - 5 + j * 2) * speed)); s += u * v; p += v * v; } c[o] = s / std::sqrt(p); if (c[o] > c[top]) top = o; }
                double f = 0; if (top > 0 && top < 10) { float l = c[top - 1], m = c[top], r = c[top + 1], q = l - 2 * m + r; if (q < -1e-9f) f = 0.5 * (l - r) / q; }
                at += (top - 5 + f) * speed;
                // la suite exacte de ce qui joue, si l'heure le permet : aucun raccord
                if (std::fabs(h.g.at - at) < 0.75 * speed) at = h.g.at;
                if (at < h.from && !h.back) at = std::min(now, h.from);
                go(at, stop, kJoin, std::max(0.f, std::min(1.f, best)));
            }
        }
        if (h.dying && (h.fade -= 1 / 64.f) <= 0) { h.on = false; break; }
        float s = say(h.g, now);
        if (h.mix < 1) { float x = h.mix, y = 1 - x; s = (s * x + say(h.old, now) * y) / std::sqrt(x * x + y * y + 2 * h.like * x * y); h.mix = std::min(1.f, h.mix + h.step); h.old.at += speed; }
        float v = h.vol * h.fade * (h.env + (e1 - h.env) * float(i + 1) / B) * std::min(1.f, float(h.age + 1) / 16);
        if (!loop) v *= std::min(1.f, float((h.len - h.rel) / pace) / 192);
        out[i] += s * v; aux[i] += s * v;
        h.g.at += speed; h.g.gain += gain; h.rel += pace; h.left--; h.age++;
    }
    h.env = e1; if (h.env < 1e-4f) h.on = false;
}

/// GRAIN. `mode` : 1 le temps avance, 2 il est figé à `place`. `spread` : la dispersion ; `turned` : la part à l'envers.
struct Cloud { int mode; float place, spread, turned; };
static void scatter(const Wave &w, Head &h, double pace, double speed, bool hold, bool gate, float size, float decay, const Cloud &c, float *out, float *aux) {
    bool held = hold && (gate || h.age < 6 * B), loop = held && !h.dying, still = c.mode == 2;
    auto dice = [&] { h.seed ^= h.seed << 13; h.seed ^= h.seed >> 17; h.seed ^= h.seed << 5; return float(h.seed >> 8) / 16777216.f; };
    h.len = h.span;
    const float L = SR * 0.01f * std::pow(60.f, std::max(0.f, std::min(1.f, size))), wide = c.spread * c.spread;      // de 10 à 600 ms
    auto sow = [&](float age) {
        for (Speck &s : h.s) {
            if (s.len > 0) continue;
            float far = dice() * 2 - 1, near = dice() * 2 - 1, oct = dice(), up = dice(); bool back = dice() < c.turned;
            double rate = speed * (oct < (c.spread - 0.5f) * 0.7f ? up < 0.5f ? 0.5 : 2 : 1); float len = float(std::min(double(L), w.n / rate)); double run = len * rate;
            double at = (still ? w.n * double(c.place) * 0.999 : h.from + h.rel) + far * wide * w.n * 0.5 + near * std::min(360.f, L * 0.08f) - (still ? run / 2 : 0);
            at = std::max(0.0, std::min(double(w.n) - run, at));
            s = {(back ? at + run : at) + (back ? -rate : rate) * age * len, back ? -rate : rate, age * len, len};
            break;
        }
        h.left = std::max(24, int(L / 4 * (1 + (0.15f + 0.85f * c.spread) * (dice() - 0.5f))));
    };
    if (h.left < 0 && !h.dying) { sow(0.7f); sow(0.45f); sow(0.2f); h.left = int(L / 20); }      // l'attaque est franche : le nuage est déjà formé
    float e1 = held || (!hold && !still && decay > 0.995f) ? h.env : h.env * std::exp(-float(B) / SR / (hold ? 0.01f * std::pow(100.f, decay) : 0.02f * std::pow(200.f, decay)));
    for (int i = 0; i < B; i++) {
        if (!still && h.rel >= h.len) { if (!loop) { h.on = false; break; } h.rel = std::fmod(h.rel, h.len); }
        if (h.dying && (h.fade -= 1 / 64.f) <= 0) { h.on = false; break; }
        if (!h.dying && h.left <= 0) sow(0);
        float sum = 0;
        for (Speck &s : h.s) {
            if (s.len <= 0) continue;
            float x = s.age / s.len; if (x >= 1) { s.len = 0; continue; }
            float p = 4 * x * (1 - x); sum += peek(w, s.at) * p * p; s.at += s.rate; s.age++;
        }
        float v = 0.7f * h.vol * h.fade * (h.env + (e1 - h.env) * float(i + 1) / B) * std::min(1.f, float(h.age + 1) / 48);
        if (!loop && !still) v *= std::min(1.f, float((h.len - h.rel) / pace) / 960);
        out[i] += sum * v; aux[i] += sum * v;
        h.rel += still ? 0 : pace; h.left--; h.age++;
    }
    h.env = e1; if (h.env < 1e-4f) h.on = false;
}

/// Un bloc. `size` : la part de la tranche, prise au départ et à chaque tour de boucle ; `out` et `aux` : à l'endroit, à l'envers.
static void spin(const Wave &w, Deck &d, double pace, float semis, bool hold, bool gate, float size, float decay, bool back, bool backward, const Cloud &cloud, float *out, float *aux) {
    const double speed = std::pow(2.0, std::max(-72.f, std::min(72.f, semis)) / 12);
    // CALÉ, en GRAIN ou non, en pleine note : une seconde tête prend la suite au même endroit
    const int mode = cloud.mode ? 2 : pace > 0 ? 1 : 0;
    if (Head &h = d.h[0]; h.on && !h.dying && h.mode != mode) {
        if (h.age > 0) { d.h[1] = h; d.h[1].dying = true; h.age = 0; }
        h.mode = mode; h.left = -1; for (Speck &s : h.s) s.len = 0;
    }
    for (Head &h : d.h) {
        if (!h.on) continue;
        if (h.mode == 2) { scatter(w, h, pace > 0 ? pace : 1, speed, hold, gate, size, decay, cloud, out, aux); continue; }
        if (h.mode == 1) { stretch(w, h, std::max(1e-9, pace), speed, hold, gate, size, decay, back && backward, out, aux); continue; }
        bool held = hold && (gate || h.age < 6 * B), loop = held && !h.dying;
        auto fit = [&] { h.len = std::min(h.span, std::max(480.0, h.span * size)); };
        if (h.len <= 0) fit();
        double L = h.len, X = std::min(L / 4, 128 * speed);
        float e1 = held || (!hold && decay > 0.995f) ? h.env : h.env * std::exp(-float(B) / SR / (hold ? 0.01f * std::pow(100.f, decay) : 0.02f * std::pow(200.f, decay)));
        for (int i = 0; i < B; i++) {
            if (h.rel >= L) { if (!loop) { h.on = false; break; } h.rel = std::fmod(h.rel, L); fit(); L = h.len; X = std::min(L / 4, 128 * speed); if (h.rel >= L) h.rel = 0; }
            if (h.dying && (h.fade -= 1 / 64.f) <= 0) { h.on = false; break; }
            float v = h.vol * h.fade * (h.env + (e1 - h.env) * float(i + 1) / B) * std::min(1.f, float(h.age + 1) / 16);
            double at = h.from + h.rel, end = h.from + L;
            float z = h.rel > L - X ? float((L - h.rel) / X) : 1, s = peek(w, at) * z;
            if (z < 1 && loop) s += peek(w, at - L) * (1 - z);
            out[i] += s * v;
            if (back) { float u = peek(w, end - 1 - h.rel) * z; if (z < 1 && loop) u += peek(w, end - 1 - h.rel + L) * (1 - z); aux[i] += u * v; }
            h.rel += speed; h.age++;
        }
        h.env = e1; if (h.env < 1e-4f) h.on = false;
    }
}

struct Svf {                            // filtre à état variable, forme topologique
    float s1 = 0, s2 = 0, g = 0, a = 0;
    static constexpr float k = 0.8f;
    void set(float hz) { g = std::tan(float(M_PI) * std::min(hz, 21000.f) / SR); a = 1 / (1 + g * (g + k)); }
    void run(float x, float &lp, float &hp) {
        hp = (x - (k + g) * s1 - s2) * a;
        float bp = g * hp + s1; s1 = g * hp + bp;
        lp = g * bp + s2; s2 = g * bp + lp;
    }
};

const double kArpRate[TR_ARP_RATES] = {4, 2, 4 / 3.0, 1, 2 / 3.0, 0.5};     // la durée d'un pas d'arpège, en pas
const int8_t kArpChord[TR_ARP_CHORDS][6] = {
    {0, -1}, {0, 12, -1}, {0, 7, -1}, {0, 4, 7, -1}, {0, 3, 7, -1}, {0, 5, 7, -1}, {0, 4, 7, 10, -1}, {0, 4, 7, 11, -1}, {0, 3, 7, 10, -1},
    {0, 4, 7, 9, 14, -1}, {0, 4, 7, 11, 14, -1}, {0, 3, 7, 10, 14, -1}, {0, 3, 7, 10, 14, 17}, {0, 3, 6, 9, -1}, {0, 4, 8, -1},
};

struct Arp {
    float p[TR_ARP_PARAMS]; tr_step s[TR_ARP_STEPMAX];
    bool down[128]; int fingers;        // les touches enfoncées
    int held[16], nh, vel;              // ce qui s'égrène, dans l'ordre d'arrivée
    bool step; double until; int chord; float lock[TR_LOCKS];      // l'arpège vient d'un pas du séquenceur, et finit avec lui
    double origin; int64_t tick, wrote;
    int pos, dir, oct, count, loop; bool tied;
    ArpOrder o;
    bool is(int k) const { return p[k] > 0.5f; }
    int at(int k, int top) const { return std::max(0, std::min(top, int(p[k] + 0.5f))); }
    double rate() const { return kArpRate[at(TR_ARP_RATE, TR_ARP_RATES - 1)]; }
    bool playing() const { return nh > 0 && !step; }     // tenu par les doigts, ou par MAINTIEN
    void clear() { nh = 0; step = false; tied = false; }
    void restart() { dir = 1; oct = count = loop = 0; tied = false; wrote = -1; pos = at(TR_ARP_DIR, 3) == 1 ? at(TR_ARP_LENGTH, TR_ARP_STEPMAX) - 1 : 0; o.restart(); }
};

/// Une voix de plus, pour les accords. Elle suit sa piste, avec sa propre note et son propre départ.
struct Extra {
    plaits::Voice voice; Deck deck;
    alignas(16) char ram[65536];
    float note, target, next, want, gates[kLead], chip, amp;
    int soon, fall, wait, low, nextOut, wantOut, sent, still; bool gate, tie, slide;
};

/// Un oscillateur et les voix de son accord.
struct Osc {
    Extra more[TR_VOICES - 1]; bool sounding; float norm, chip, aux;
    plaits::Voice voice; Wave *wave; Deck deck; double cueFrom, cueSpan; uint32_t cueSeed;       // cue : la tranche de la note en cours
    alignas(16) char ram[65536];
    void boot();
};
struct Track : Osc {
    int voices;
    Osc two; float twin[TR_PARAMS], shift, nextShift, blend, mixA, mixB; bool twinned() const { return twin[TR_ENGINE] >= 0; }      // LE FONDU ; shift : ce qui sépare les deux, en demi-tons
    float p[TR_PARAMS];
    // la note en cours
    float note, target, glide, vel, velNow, lock[TR_LOCKS];
    bool gate; float gateLeft;          // en blocs ; négatif : tenue à la main
    int low;                            // blocs de silence du TRIG avant une nouvelle attaque
    int wait, nextOut; float nextNote, nextVel, nextLock[TR_LOCKS]; bool nextSlide; int own, swept, hand;      // l'accord et l'égrené du pas qui joue ; ceux des doigts, ensemble
    float gates[kLead];
    // les répétitions d'un pas
    int again; double againAt, againEvery; tr_step againStep;
    int held; int heldStep; double heldFrom; int heldPattern; tr_step heldWrite;
    int64_t skip;
    int64_t late, early; double lateAt; float touch;        // le groove : le pas qui attend son heure, celui parti en avance, et la force de la main
    double lfo[2]; int turns[2];
    float gain, panL, panR, sendD, sendR, drive, cut, trim;
    Svf lp, hp;
    // BROYER : le dernier échantillon gardé. BÉGAYER : la boucle part de `from` et dure `size` ; à `turn`, autre chose prend la suite
    float crush, grain, stuck;
    bool loop, fresh, was; int chop; int64_t cell, from, anchor, turn; double size, size2, born; float caught;
};
const int kGrab = 1 << 18, kFade = 60;      // le raccord tient dans l'avance qu'on a sur l'attaque
static float grab[TR_TRACKS][kGrab], grabGain[TR_TRACKS][kGrab / 8];

/// L'horloge MIDI reçue, 24 impulsions par noire. Les instants sont ceux du Mac ; `phase` est celui, lissé, de la dernière impulsion.
struct Follow {
    bool on, alive, armed; int64_t tick, from, stopped; int spp, n;
    double last, phase, period, hist[24];
};

/// L'horloge lue par l'autre fil : impaire pendant qu'on l'écrit.
std::atomic<uint32_t> sClockTurn{0}; std::atomic<double> sClock[4]; std::atomic<bool> sClockOn{false};
int grain(const float *p) { return std::max(0, std::min(2, int(p[TR_GRAIN] + 0.5f))); }

struct Engine {
    Track t[TR_TRACKS]; Arp arp[TR_TRACKS]; double freePos;  // l'heure de l'arpège quand rien ne joue
    float g[TR_GLOBALS];
    // le MIDI qui sort, et l'heure du Mac au début du bloc
    bool outNotes, outClock; int64_t outTick; int sent[TR_TRACKS]; Follow f; double host, perFrame, hostNext, inc;
    bool link, announce, others; double shift;      // Ableton Link ; un départ à annoncer ; les autres jouent ; l'écart entre nos pas et ceux de la session
    float tempo() const { return link ? float(lk_tempo()) : f.on && f.period > 0 ? float(std::max(20.0, std::min(320.0, 2.5 * SR * perFrame / f.period))) : g[TR_TEMPO]; }
    void emit(double at, int size, int a, int b = 0, int c = 0); void ticks(double from); void realtime(int status, int value, double at); double pull(); void locate(double);
    tr_step steps[TR_PATTERNS][TR_TRACKS][TR_STEPS];
    uint8_t len[TR_PATTERNS][TR_TRACKS];
    // les mouvements : un point par pas, et la valeur du bouton là où il n'y en a pas
    float path[TR_PATTERNS][TR_TRACKS][TR_PARAMS][TR_STEPS]; uint8_t span[TR_PATTERNS][TR_TRACKS][TR_PARAMS];
    uint64_t moves[TR_PATTERNS][TR_TRACKS], touched[TR_TRACKS];     // un bit par réglage : il a des points ; une main le tient
    const float *moved(int k, float *q);
    // MACRO : l'arrivée de chaque bouton visé, les boutons généraux en dernier ; et la ligne que le motif fait suivre à MACRO
    float aim[TR_TRACKS + 1][TR_PARAMS], ride[TR_PATTERNS][TR_STEPS], mac; uint64_t aims[TR_TRACKS + 1]; uint8_t rideSpan[TR_PATTERNS]; uint16_t rides; bool rideHeld;
    float toward(int k, int i, float v) const { return aims[k] >> i & 1 && mac > 0 ? v + (aim[k][i] - v) * mac : v; }
    float whole(int i) const { return toward(TR_TRACKS, i, g[i]); }
    void drift();

    bool playing, rec;
    int pattern, queued, chainFrom, chainTo, queuedTo;
    double pos;                         // en pas, depuis PLAY
    int pitches, unscaled;              // la gamme commune, et les pistes qui n'y vont pas
    bool scaled(int k) const { return scaled(k, t[k].p); }
    bool scaled(int k, const float *p) const { int g = int(p[TR_ENGINE] + 0.5f); return pitches && !(unscaled >> k & 1) && g != 17 && g != 18 && (g < 21 || (g == TR_WAV && (p[TR_HARM] * TR_WAV_CUTS < 1 || grain(p)))); }       // un WAV découpé n'est pas une note
    int tuned(int k, int note) const { int up = int(std::lround(t[k].p[TR_TUNE])); return scaled(k) ? tr_snap(pitches, note + up) - up : note; }
    // le morceau
    struct { uint8_t pattern, turns, mutes, exit; int16_t bars, from; } song[TR_SONG];      // bars : sa durée en mesures, à la place des tours ; from : la mesure du motif où elle entre
    int songLen, songAt, songTurn, songNext, songFrom; bool songOn, songLoop, songIn; uint8_t hush;     // hush : les pistes que la partie fait taire
    bool sings() const { return songOn && songLen > 0; }
    bool quiet(int k) const { return t[k].p[TR_MUTE] > 0.5f || (hush >> k & 1); }
    int longest() const { int n = 1; for (int k = 0; k < TR_TRACKS; k++) n = std::max(n, int(len[pattern][k])); return n; }
    void songPlay(int i) { songAt = i; songTurn = 0; songNext = -1; songIn = true; pattern = chainFrom = chainTo = song[i].pattern; queued = -1; start = next - 16 * song[i].from; }
    /// Ce qu'il reste à jouer de la partie, en pas, juste avant le pas `n`.
    int songLeft(int64_t n) const { const auto &s = song[songAt]; return s.bars ? int(16 * (s.bars + s.from) - (n - start)) : (s.turns - songTurn) * longest() - int((n - start) % longest()); }
    void songSeek(); void songEnd();
    int run = 0;
    // LA SCÈNE : les pistes à couper ou à remettre au début de la mesure
    int planWhich = 0, planMute = 0, planId = 0; bool planOn = false;
    void carry();
    void note(int k, double at, const tr_step &s, bool up, bool arped);
    int64_t next, start;                // prochain pas à jouer ; pas où le motif a commencé
    uint32_t seed;

    float dly[2][1 << 18]; int dw; float dtime, dlp[2], dhp[2];
    uint16_t room[32768]; rings::Reverb reverb;
    float duckEnv, duck, limit, vol, satur;

    // la prise : des instants en échantillons, comptés depuis le démarrage
    int takePhase, takeShown, takeBars; bool takeHalt, takeCut, takeStems;
    float stem[TR_STEMS][2][plaits::kMaxBlockSize];      // ce que chaque piste met dans le mélange, puis l'écho et la réverbération
    int64_t clock, takeFrom, takeTo, takeStep; double takePos;
    void takeAtStep(); void takeStop(int64_t at, bool cut);

    // les touches à tenir
    bool hold[TR_HOLDS];
    int lent; bool held(int w) const { return hold[w] || (lent >> w & 1); }     // lent : les touches que le passage tient lui-même
    void turned(int w, bool on); void lend(int mask);
    // le passage : ce que joue la fin d'une partie. rolls : la piste du roulement ; cuts : celles qu'il coupe ; le filtre s'ouvre jusqu'au pas openTo
    int passage, remain, rolls, cuts; double openTo, openFor; bool ending; int64_t rest;
    void leave(); int roller() const;
    int roll; int64_t rollAt; double rollStep; float rollMix;           // 0 : rien ; 1 : attend un pas ; 2 : prend, puis répète ; 3 : s'efface
    int tape, tapeN; double tapePos; float tapeMix;                     // 1 : ralentit ; 2 : s'efface
    float sweep, thrown; Svf dark[2 * TR_STEMS];
    void holds(); bool ghost(int, int64_t); void rollGo() { roll = 2; rollMix = 1; rollAt = clock + kTakeLead; rollStep = B / std::max(1e-9, inc > 0 ? inc : perBlock()); }
    bool live(const tr_step &s) const { return s.on && !(s.spare == 1 && !held(TR_FILL)) && !(s.spare == 2 && held(TR_FILL)); }

    float outL[plaits::kMaxBlockSize], outR[plaits::kMaxBlockSize]; int left;

    void boot(); void block(); void drain(); void handle(const Cmd &);
    void sequence(); void fireStep(int, int64_t); void fire(int, float note, float vel, float gateBlocks, bool slide, const float *lock, int chord);
    void voice(int, float *, float *, float *, float *);
    double seen;                        // le pas où commence ce bloc, en lecture ou non
    void stammer(int k, float sway); float caught(Track &x, int k, int i, float y, float gain);
    int chordal, tonic;                 // la gamme des accords
    void spell(int k, bool tie); void twin(int k, const float *p, const float *mod, bool cue, float trig, float level, float *y, float &gain); bool chord(int k, Osc &o, const float *p, plaits::Patch a, plaits::Modulations m, bool own, float *out, float *aux);
    float wavGain(const Track &x) const { float v = std::min(1.f, x.vel); return v * (0.4f + 0.6f * v); }
    bool rings(int k, int n) const { if (sent[k] == n) return true; for (const Extra &c : t[k].more) if (c.sent == n) return true; return false; }
    void live(int, int, int);
    void arpKey(int, int, int); void arpBuild(Arp &); void arpFire(int, double at); void arps(double now);
    double swung(double at) const; double lean(int k, int64_t n, bool even) const; bool firm(int64_t n); void dispatch(int k, int64_t n); void feel(int k, int64_t n);
    float rnd() { seed = seed * 1664525u + 1013904223u; return (seed >> 8) / 16777216.f; }
    /// Un WAV CALÉ : combien d'échantillons du fichier passent à chaque échantillon joué. 0 : à sa vitesse.
    double pace(const Osc &x, const float *p) const { return p[TR_BEATS] < 0.5f || !x.wave ? 0 : std::max(0.0, playing && inc > 0 ? inc : perBlock()) / B * x.wave->n / (4.0 * p[TR_BEATS]); }
    void clockAt(double at) {
        uint32_t n = sClockTurn.load(std::memory_order_relaxed); sClockTurn.store(n + 1, std::memory_order_relaxed); std::atomic_thread_fence(std::memory_order_release);
        sClock[0].store(host + kTakeLead * perFrame, std::memory_order_relaxed); sClock[1].store(at, std::memory_order_relaxed); sClock[2].store(playing ? double(start) : 0, std::memory_order_relaxed);
        sClock[3].store(B / std::max(1e-9, inc > 0 ? inc : perBlock()) * perFrame, std::memory_order_relaxed); sClockOn.store(playing, std::memory_order_relaxed);
        sClockTurn.store(n + 2, std::memory_order_release);
    }
    double perBlock() const { return B * double(tempo()) * 4 / 60 / SR; }       // pas par bloc
};
static Engine e;
const int kRoll = 1 << 17, kTape = 1 << 16;
static float rolled[kRoll][2 * TR_STEMS], taped[kTape][2 * TR_STEMS];

Ring<Cmd, 65536> uiQ;
Ring<Cmd, 1024> midiQ;
Ring<tr_played, 2048> played; Ring<tr_written, 1024> written; Ring<tr_midi, 2048> midiOut;
Ring<float, 1 << 20> take; Ring<float, 1 << 23> stems;      // dix secondes d'avance chacune
std::atomic<bool> lost{false}, sTakeCut{false};
std::atomic<int> sTake{0}, sTakeBars{0};
std::atomic<double> sTakeAt{0};
std::atomic<float> peaks[10], scope[TR_TRACKS][TR_SCOPE];
std::atomic<uint32_t> scopeAt{0}, hits[TR_TRACKS];
Ring<Wave *, 4096> spent; std::atomic<float> sHead[TR_TRACKS], sSpeck[TR_TRACKS][TR_SPECKS];       // les WAV dont le fil audio ne se sert plus
void toss(Wave *w) { if (w) { delete[] w->d; delete[] w->hit; delete[] w->sum; delete w; } }
std::atomic<double> lfoAt[TR_TRACKS][2];
std::atomic<float> sTempo; std::atomic<int> sSync;
std::atomic<int> sPattern, sQueued, sStep[TR_TRACKS], sArp[TR_TRACKS], sNote[TR_TRACKS], sHeard[TR_TRACKS], sForm[TR_TRACKS];
std::atomic<bool> sPlaying, sRec;
std::atomic<double> sPos; std::atomic<int> sSong{-1}, sTurn{0}, sPassage{0}, sSongNext{-1}, sSongFrom{0};
std::atomic<float> sDuck; std::atomic<int> sPlanned{0};

bool enveloped(int engine) { return (engine >= 2 && engine <= 4) || (engine >= 19 && engine != TR_WAV); }     // moteurs qui ont leur propre enveloppe et leur accent

void Osc::boot() {
    std::memset(ram, 0, sizeof ram);
    toss(wave); wave = nullptr; deck.clear(); cueFrom = cueSpan = 0; cueSeed = 0;
    stmlib::BufferAllocator a(ram, sizeof ram);
    voice.Init(&a);
    for (Extra &c : more) {
        c.deck.clear(); std::memset(c.ram, 0, sizeof c.ram); stmlib::BufferAllocator b(c.ram, sizeof c.ram); c.voice.Init(&b);
        c.note = c.target = c.next = c.want = 48; std::fill(c.gates, c.gates + kLead, 0.f); c.chip = c.amp = 0;
        c.soon = c.fall = c.sent = -1; c.wait = c.low = c.nextOut = c.wantOut = c.still = 0; c.gate = c.tie = c.slide = false;
    }
    sounding = false; norm = 1; chip = aux = 0;
}
void Engine::boot() {
    std::memset(static_cast<void *>(g), 0, sizeof g);
    for (int k = 0; k < TR_TRACKS; k++) {
        Track &x = t[k];
        x.boot(); x.two.boot(); x.own = x.swept = x.hand = 0;
        std::fill(x.twin, x.twin + TR_PARAMS, 0.f); x.twin[TR_ENGINE] = -1; x.twin[TR_TRIM] = 1; x.shift = x.nextShift = x.blend = x.mixB = 0; x.mixA = 1;
        x.voices = 1;
        std::fill(x.p, x.p + TR_PARAMS, 0.f);
        x.p[TR_ENGINE] = 8; x.p[TR_TRIM] = 1; x.p[TR_LEVEL] = 0.7f; x.p[TR_HARM] = x.p[TR_TIMBRE] = x.p[TR_MORPH] = x.p[TR_DECAY] = x.p[TR_COLOR] = 0.5f;
        x.note = x.target = 48; x.vel = x.velNow = 0; x.glide = 1;
        std::fill(x.lock, x.lock + TR_LOCKS, -1.f);
        x.gate = false; x.gateLeft = 0; x.low = 0; x.wait = 0;
        std::fill(x.gates, x.gates + kLead, 0.f);
        x.again = 0; x.held = -1; x.heldStep = -1; x.skip = x.late = x.early = -1; x.touch = 1; x.lfo[0] = x.lfo[1] = 0; x.turns[0] = x.turns[1] = 0;
        x.trim = x.gain = x.sendD = x.sendR = x.drive = x.cut = 0; x.panL = x.panR = 0.7f;
        x.lp = Svf(); x.hp = Svf();
        x.crush = x.grain = x.stuck = x.caught = 0; x.loop = x.fresh = x.was = false; x.chop = 0; x.cell = -1; x.from = x.anchor = 0; x.turn = -1; x.size = x.size2 = 1; x.born = 0;
        for (int q = 0; q < TR_PATTERNS; q++) {
            len[q][k] = 16;
            for (auto &s : steps[q][k]) s = tr_step{0, 48, 100, 100, 1, 0, 4, 0, {-1, -1, -1, -1}};
        }
    }
    g[TR_TEMPO] = 120; g[TR_VOLUME] = 0.8f; g[TR_DLY_TIME] = 7; g[TR_DLY_FEED] = 0.4f; g[TR_ROOM] = 0.5f;
    for (Arp &a : arp) {
        std::memset(static_cast<void *>(&a), 0, sizeof a);
        a.p[TR_ARP_OCTAVES] = 1; a.p[TR_ARP_RATE] = 3; a.p[TR_ARP_GATE] = 0.5f; a.p[TR_ARP_LENGTH] = 1;
        for (auto &s : a.s) s = tr_step{1, 64, 100, 100, 1, 0, 50, 0, {-1, -1, -1, -1}};
        a.restart();
    }
    std::fill(hold, hold + TR_HOLDS, false); roll = tape = tapeN = 0; rollAt = 0; rollStep = 6000; tapePos = 0; rollMix = tapeMix = sweep = thrown = 0;
    lent = passage = remain = cuts = 0; rolls = -1; openTo = openFor = 0; ending = false; rest = 0;
    freePos = seen = 0;
    outNotes = outClock = false; outTick = 0; host = hostNext = 0; perFrame = 1; inc = 0;
    link = announce = others = false; shift = 0;
    std::memset(static_cast<void *>(&f), 0, sizeof f); f.spp = -1;
    for (int &n : sent) n = -1;
    std::fill(&path[0][0][0][0], &path[0][0][0][0] + sizeof path / sizeof(float), float(TR_NO_POINT)); std::memset(span, TR_STEPS, sizeof span);
    std::memset(aim, 0, sizeof aim); std::memset(aims, 0, sizeof aims); std::fill(&ride[0][0], &ride[0][0] + sizeof ride / sizeof(float), float(TR_NO_POINT)); std::memset(rideSpan, TR_STEPS, sizeof rideSpan); mac = 0; rides = 0; rideHeld = false;
    std::memset(moves, 0, sizeof moves); std::memset(touched, 0, sizeof touched);
    playing = rec = false; pattern = 0; queued = -1; chainFrom = chainTo = queuedTo = 0;
    pitches = unscaled = 0; chordal = 4095; tonic = 0;
    songLen = songAt = songTurn = songFrom = 0; songNext = -1; songOn = songLoop = songIn = false; hush = 0;
    pos = 0; next = start = 0; seed = 1;
    std::memset(dly, 0, sizeof dly); dw = 0; dtime = 12000; dlp[0] = dlp[1] = dhp[0] = dhp[1] = 0;
    std::memset(static_cast<void *>(&reverb), 0, sizeof reverb);
    reverb.Init(room);
    reverb.set_amount(1); reverb.set_input_gain(0.2f); reverb.set_lp(0.7f); reverb.set_time(0.7f);
    duckEnv = 0; duck = 1; limit = 0; vol = 0; satur = 0; left = 0;
    takePhase = takeShown = takeBars = 0; takeHalt = takeCut = false; clock = 0; takeFrom = takeTo = -1; takeStep = 0; takePos = 0;
}

/// L'accord et l'égrené d'un pas, en un seul nombre.
static int worn(const tr_step &s) { return s.chord | s.strum << 8; }
static void wear(tr_step &s, int w) { s.chord = uint8_t(w & 255); s.strum = uint8_t(w >> 8); }
/// L'écart entre deux notes, de 0 à 1 : celui du pas s'il en a un, sinon celui de la piste.
static float strummed(const Track &x, const float *p) { return std::max(0.f, std::min(1.f, x.swept ? float(x.swept - 1) / 100.f : p[TR_STRUM])); }

/// Prépare une attaque ; elle sonnera dans kLead blocs. gateBlocks < 0 : jusqu'au relâchement.
void Engine::fire(int k, float note, float vel, float gateBlocks, bool slide, const float *lock, int chord) {
    Track &x = t[k]; x.own = chord & 255; x.swept = chord >> 8;
    bool tie = slide && x.gate;         // lié : la hauteur glisse sans nouvelle attaque
    x.nextNote = float(tuned(k, int(note))); x.nextOut = scaled(k) ? tr_snap(pitches, int(note)) : int(note); x.nextVel = x.touch == 1 ? vel : std::max(0.02f, std::min(1.f, vel * x.touch)); x.nextSlide = slide; x.wait = kLead;
    for (int i = 0; i < TR_LOCKS; i++) x.nextLock[i] = lock ? lock[i] : -1.f;
    if (!tie) x.low = 2;
    x.gate = true; x.gateLeft = gateBlocks < 0 ? -1 : std::max(4.f, gateBlocks) + (tie ? 0 : 2);
    if (!playing && !tie && !arp[k].playing()) { x.born = freePos; x.cell = -1; }       // à l'arrêt, c'est la note jouée qui donne le temps
    if (x.twinned()) {                  // la même note pour le second, avec son propre TON, et dans la gamme lui aussi
        int b = int(note) + int(std::lround(x.twin[TR_TUNE]));
        x.nextShift = float((scaled(k, x.twin) ? tr_snap(pitches, b) : b) - int(x.nextNote) - int(std::lround(x.p[TR_TUNE])));
    }
    spell(k, tie);
    hits[k].fetch_add(1, std::memory_order_relaxed);
}

/// L'accord de la note qui part : chaque voix reçoit la sienne, et l'heure où elle part.
void Engine::spell(int k, bool tie) {
    Track &x = t[k];
    int g = int(x.p[TR_ENGINE] + 0.5f), kind = g == 17 || g == 18 || (g >= 21 && g != TR_WAV) ? 0 : x.own ? (x.own - 1) % TR_CHORDS : int(x.p[TR_CHORD] + 0.5f), way = x.own > TR_CHORDS ? std::min(int(TR_VOICINGS), (x.own - 1) / TR_CHORDS) - 1 : int(x.p[TR_VOICING] + 0.5f), up = int(std::lround(x.p[TR_TUNE])), out[TR_VOICES], root = int(x.nextNote) + up;
    x.voices = tr_chord(kind, way, chordal, tonic, root, out);
    float gap = strummed(x, x.p) * 0.08f * SR / B;
    for (Osc *o : {static_cast<Osc *>(&x), &x.two}) for (int j = 0; j < TR_VOICES - 1; j++) {
        Extra &c = o->more[j];
        if (j + 1 >= x.voices) { c.soon = -1; continue; }
        c.want = float(out[j + 1] - up); c.wantOut = x.nextOut + out[j + 1] - root;
        c.soon = int(gap * (j + 1)); c.fall = -1; c.tie = tie && c.gate;
    }
}

void Engine::fireStep(int k, int64_t n) {
    Track &x = t[k];
    int l = len[pattern][k], i = int((n - start) % l);
    sStep[k].store(i, std::memory_order_relaxed);
    if (x.skip == n) { x.skip = -1; return; }
    if (k == rolls) {           // le roulement : croches, doubles, puis triples, de plus en plus fort
        if (x.held >= 0 || arp[k].playing() || (remain > 8 && remain % 2)) return;
        int j = 0; while (j < l && !steps[pattern][k][j].on) j++;
        if (j == l) return;
        tr_step s = steps[pattern][k][j];
        for (int q = 0; q < l; q++) if (steps[pattern][k][q].on && steps[pattern][k][q].vel > s.vel) s = steps[pattern][k][q];
        s.vel = uint8_t(std::max(1.f, 120 * (0.3f + 0.7f * float(16 - std::min(16, remain)) / 15))); s.slide = 0;
        int r = remain <= 4 ? 2 : 1;
        x.again = r - 1; x.againEvery = 1.0 / r; x.againAt = pos + x.againEvery; x.againStep = s;
        fire(k, s.note, s.vel / 127.f, float(0.5 / r / perBlock()), false, s.lock, worn(s));
        return;
    }
    const tr_step &s = steps[pattern][k][i];
    if (!live(s)) { if (held(TR_FILL) && !s.on) ghost(k, n); return; }
    if (s.prob < 100 && !(held(TR_FILL) && s.prob > 0) && rnd() * 100 >= s.prob) return;       // FILL : plus de hasard, tout joue
    if (x.held >= 0 || arp[k].playing()) return;            // les doigts passent avant la machine
    Arp &a = arp[k];
    if (a.is(TR_ARP_ON) && a.is(TR_ARP_STEPS)) {
        a.held[0] = s.note; a.nh = 1; a.vel = s.vel; a.step = true;
        int gap = 1, first = 0;
        while (gap < l && !live(steps[pattern][k][(i + gap) % l])) gap++;
        while (!live(steps[pattern][k][first])) first++;
        a.until = double(n + gap);          // jusqu'au pas suivant, ou jusqu'à lui-même s'il est seul
        std::copy(s.lock, s.lock + TR_LOCKS, a.lock); a.chord = worn(s);
        a.origin = double(n); a.tick = 0; x.again = 0;
        if (i == first) a.restart();        // l'arpège court d'un pas à l'autre, et reprend à chaque tour de la piste
        arpBuild(a);
        if (a.o.m > 1 || a.at(TR_ARP_LENGTH, TR_ARP_STEPMAX) > 1) return;
        a.clear();                          // une seule hauteur et pas de motif : rien à égrener, le pas se joue tel quel
    }
    const tr_step &after = steps[pattern][k][(i + 1) % l];
    int r = std::max(1, int(s.ratchet));
    if (held(TR_FILL) && r == 1 && s.spare == 0 && int(x.p[TR_ENGINE] + 0.5f) == 23 && rnd() < 0.3f) r = 2;
    double gate = s.len / 8.0;
    if (r > 1) gate = std::min(gate, 0.5) / r * 1.2;
    else if (live(after) && after.slide) gate = std::max(gate, 1.6);       // assez long pour atteindre le pas lié, même avec du swing
    x.again = r - 1; x.againEvery = 1.0 / r; x.againAt = pos + x.againEvery; x.againStep = s;
    fire(k, s.note, s.vel / 127.f, float(gate / perBlock()), s.slide, s.lock, worn(s));
}

/// FILL, là où rien n'est écrit : les percussions, sauf la grosse caisse, remplissent les trous, de plus en plus fort vers la fin de la mesure.
/// Une piste où l'on a écrit ses propres pas de FILL joue ceux-là, et rien d'autre.
bool Engine::ghost(int k, int64_t n) {
    Track &x = t[k];
    int eng = int(x.p[TR_ENGINE] + 0.5f), l = len[pattern][k], i = int((n - start) % l), from = -1;
    if (!(eng == 17 || eng == 18 || eng == 22 || eng == 23) || x.p[TR_HOLD] > 0.5f || x.held >= 0 || arp[k].playing()) return false;
    for (int j = 1; j < l; j++) {
        const tr_step &s = steps[pattern][k][(i - j + l) % l];
        if (s.on && s.spare == 1) return false;
        if (from < 0 && live(s)) from = (i - j + l) % l;
    }
    if (from < 0) return false;
    float b = float((n - start) % 16) / 15;
    if (rnd() >= 0.12f + 0.5f * b * b) return false;
    tr_step s = steps[pattern][k][from];
    s.vel = uint8_t(std::min(127.f, std::max(1.f, s.vel * (0.45f + 0.45f * b)))); s.slide = 0;
    int r = b > 0.7f && rnd() < 0.35f ? 2 : 1;
    x.again = r - 1; x.againEvery = 1.0 / r; x.againAt = pos + x.againEvery; x.againStep = s;
    fire(k, s.note, s.vel / 127.f, float(0.5 / r / perBlock()), false, s.lock, worn(s));
    return true;
}

/// Les effets à tenir, sur chaque piste séparée à l'identique : leur somme reste le mélange.
void Engine::holds() {
    const int C = 2 * TR_STEMS;
    auto at = [&](int c) -> float * { return stem[c >> 1][c & 1]; };
    for (int i = 0; roll && i < B; i++) {
        int64_t n = clock + i - rollAt;
        if (roll == 1 || n < 0) continue;
        if (roll == 3) { rollMix -= 1 / 240.f; if (rollMix <= 0) { roll = held(TR_ROLL) && playing ? 1 : 0; break; } }
        double two = std::min(double(kRoll - 1), 2 * rollStep);
        if (n < int64_t(two)) { if (roll == 2) for (int c = 0; c < C; c++) rolled[n][c] = at(c)[i]; continue; }
        double size = n < int64_t(4 * two) ? two : n < int64_t(6 * two) ? two / 2 : two / 4, ph = std::fmod(double(n), size);
        float w = float(std::min(1.0, std::min((size - ph) / 96, (ph + 1) / 24)));         // pas de clic à la couture
        for (int c = 0; c < C; c++) { float &y = at(c)[i]; y += (rolled[int(ph)][c] * w - y) * rollMix; }
    }
    for (int i = 0; tape && i < B; i++) {
        double T = std::max(0.35, std::min(1.3, 120.0 / tempo())) * SR, speed = std::max(0.0, 1 - tapeN / T);
        if (tape == 2) { tapeMix -= 1 / 480.f; if (tapeMix <= 0) { tape = 0; break; } }
        int j = int(tapePos); float fr = float(tapePos - j), w = float(std::min(1.0, speed * 5));
        if (tapeN < kTape) for (int c = 0; c < C; c++) taped[tapeN][c] = at(c)[i];
        for (int c = 0; c < C; c++) {
            float &y = at(c)[i], z = w > 0 && j + 1 < kTape ? (taped[j][c] + (taped[j + 1][c] - taped[j][c]) * fr) * w : 0;
            y += (z - y) * tapeMix;
        }
        tapePos += speed; if (tapeN < kTape) tapeN++;
    }
    // le filtre descend de six octaves en deux temps environ, et se rouvre aussitôt lâché
    float was = sweep;
    float ajar = openFor > 0 ? 0.72f * float(std::max(0.0, std::min(1.0, (openTo - pos) / openFor))) : 0;     // le filtre du passage, qui s'ouvre
    if (held(TR_SWEEP)) sweep += (1 - sweep) * (1 - std::exp(-float(B) * tempo() / 60 / SR / 0.7f)); else if (ajar > 0) sweep += (ajar - sweep) * (1 - std::exp(-float(B) / SR / 0.06f)); else sweep *= std::exp(-float(B) / SR / 0.025f);
    if (!held(TR_SWEEP) && ajar <= 0 && sweep < 0.002f) sweep = 0;
    if (sweep > 0) {
        Svf k; k.set(21000 * std::pow(2.f, -6.3f * sweep));
        for (int c = 0; c < C; c++) {
            Svf &f = dark[c]; f.g = k.g; f.a = k.a;
            if (was == 0) { f.s1 = 0; f.s2 = at(c)[0]; }
            for (int i = 0; i < B; i++) { float lo, hi, w = std::min(1.f, (was + (sweep - was) * float(i + 1) / B) * 12); f.run(at(c)[i], lo, hi); at(c)[i] += (lo - at(c)[i]) * w; }
        }
    }
}

/// `at` : en échantillons, depuis le début du bloc.
void Engine::emit(double at, int size, int a, int b, int c) { midiOut.push({host + at * perFrame, uint8_t(size), {uint8_t(a), uint8_t(b), uint8_t(c)}}); }
/// Les impulsions de ce bloc. Elles tombent avec le son, et ne suivent pas le swing.
void Engine::ticks(double from) {
    for (; double(outTick) / 6 < from + inc; outTick++) if (outClock && !f.on) {
        double at = (double(outTick) / 6 - from) / inc * B + kTakeLead;
        if (announce && outTick >= 0) { announce = false; emit(at - 48, 1, 0xFA); }     // le départ, une milliseconde avant sa première impulsion
        emit(at, 1, 0xF8);
    }
}
/// Saute à cet endroit du morceau, sur la grille du motif en cours.
void Engine::locate(double to) {
    run++;
    pos = to; next = int64_t(std::ceil(pos - 1e-9)); outTick = int64_t(std::ceil(pos * 6 - 1e-9));
    for (auto &x : t) { x.again = 0; x.late = x.early = -1; }
    for (Arp &a : arp) { if (a.step) a.clear(); a.origin = 0; a.tick = int64_t(std::ceil(pos / a.rate() - 1e-9)); }
}
void Engine::realtime(int status, int value, double at) {
    if (!f.on) return;
    const double second = SR * perFrame;
    switch (status) {
    case 0xF2: f.spp = value; break;                                                // la position, en doubles croches
    case 0xFA: f.armed = true; f.from = 0; break;                                   // on part à l'impulsion suivante
    case 0xFB: f.armed = true; f.from = f.spp >= 0 ? 6 * int64_t(f.spp) : f.stopped; break;
    case 0xFC:
        f.armed = false; f.spp = -1;
        if (playing) { f.stopped = int64_t(std::floor(pos * 6 + 0.5)); handle({PLAY, 0, 0, 0, 0, {}}); }
        break;
    case 0xF8:
        if (!f.alive || at - f.last > 0.25 * second || at <= f.last - 0.25 * second) {
            if (f.period <= 0) f.period = 2.5 * second / g[TR_TEMPO];
            f.alive = true; f.n = 0; f.phase = at;
            f.tick = playing ? int64_t(std::floor(pos * 6 + 0.5)) : 0;              // elle revient : on reprend où on en est
        } else {
            int m = std::min(f.n, 24);
            f.period = (at - f.hist[(f.n - m) % 24]) / m;
            f.phase += f.period; f.phase += (at - f.phase) * (f.n < 4 ? 1 : 0.25);
            f.tick++;
        }
        f.hist[f.n % 24] = at; f.n++; f.last = at;
        if (f.n > 4800) f.n -= 2400;                                                // un multiple de 24
        if (f.armed) {
            f.armed = false; f.spp = -1;
            if (playing) handle({PLAY, 0, 0, 0, 0, {}});
            handle({PLAY, 1, 0, 0, 0, {}});
            f.tick = f.from; f.phase = at;
            if (f.from > 0) {
                locate(double(f.from) / 6); start = next - next % longest();
                if (sings()) songSeek();
            }
        }
    }
}
/// De combien avancer pour rester avec l'horloge reçue : un peu plus vite ou un peu moins, jamais d'un saut.
double Engine::pull() {
    double step = perBlock();
    if (link) {
        double off = lk_beat(host + kTakeLead * perFrame) * 4 + shift - pos;
        if (std::fabs(off) > 1) {           // la session a changé sous nos pieds : on rejoint sa mesure par le plus court
            double turn = 16 * std::floor(off / 16 + 0.5);
            shift -= turn; off -= turn;
            if (std::fabs(off) > 1) { locate(pos + off); while (start > next) start -= 16; off = 0; }
        }
        return step * (1 + std::max(-0.4, std::min(0.6, off / 1.5)));
    }
    if (!f.on || !f.alive) return step;
    double want = (double(f.tick) + (host + kTakeLead * perFrame - f.phase) / f.period) / 6;
    return step * (1 + std::max(-0.4, std::min(0.6, (want - pos) / 1.5)));
}

/// Le pas `next` va partir : la prise commence-t-elle ici, ou finit-elle ?
void Engine::takeAtStep() {
    if (takePhase == 1 && (next - start) % 16 == 0) {
        takePhase = 2; takeStep = next; takePos = pos; takeTo = -1;
        takeFrom = clock + kTakeLead;
    } else if (takePhase == 2 && takeTo < 0 && takeBars > 0 && next == takeStep + 16 * int64_t(takeBars)) {
        // la durée exacte, à l'échantillon, et non au bloc
        takeStop(clock + int64_t(std::llround((takePos + 16.0 * takeBars - pos) / inc * B)) + kTakeLead, false);
        if (takeHalt) handle({PLAY, 0, 0, 0, 0, {}});
    }
}
void Engine::takeStop(int64_t at, bool cut) { takeTo = at; takeCut = cut; }

/// Retrouve la partie qui joue au pas `next`, compté depuis le début du morceau.
void Engine::songSeek() {
    auto dur = [&](int i) { pattern = song[i].pattern; return song[i].bars ? int64_t(16) * song[i].bars : int64_t(longest()) * song[i].turns; };
    int64_t total = 0, at = 0;
    for (int i = 0; i < songLen; i++) total += dur(i);
    int64_t n = next % total;
    for (int i = 0; i < songLen; i++) {
        int64_t d = dur(i);
        if (n < at + d) { int64_t from = next - (n - at); songPlay(i); if (song[i].bars) { start = from - 16 * song[i].from; return; } songTurn = int((n - at) / longest()); start = from + int64_t(songTurn) * longest(); return; }
        at += d;
    }
}
/// La dernière partie est finie : la lecture s'arrête, et la prise avec elle, pile sur la mesure.
void Engine::songEnd() {
    if (takePhase == 2 && takeTo < 0) {
        int64_t steps = next - takeStep;
        takeBars = int((steps + 15) / 16);
        takeStop(clock + int64_t(std::llround((takePos + double(steps) - pos) / inc * B)) + kTakeLead, steps % 16 != 0);
    }
    // la bande arrêtée et le filtre fermé le restent, le temps que les échos meurent dessous
    ending = true; handle({PLAY, 0, 0, 0, 0, {}}); ending = false; rest = clock + 4 * int64_t(SR);
}

void Engine::sequence() {
    if (f.alive && host - f.last > 0.6 * SR * perFrame) f.alive = false;
    if (link && lk_shares_start() && lk_playing() != others) {
        others = !others;
        if (others != playing) handle({PLAY, others, 1, 0, 0, {}});
    }
    inc = playing ? pull() : perBlock();
    if (!playing && lent && clock >= rest) lend(0);
    if (!playing) { clockAt(0); arps(freePos); ticks(freePos); seen = freePos; freePos += inc; return; }
    for (int k = 0; k < TR_TRACKS; k++) if (t[k].late >= 0 && pos >= t[k].lateAt) dispatch(k, t[k].late);
    for (;;) {
        double at = double(next) + ((next - start) & 1 ? g[TR_SWING] * 0.5 : 0);
        if (pos < at) break;
        for (int k = 0; k < TR_TRACKS; k++) if (t[k].late >= 0) dispatch(k, t[k].late);       // avant que le motif ne change sous ses pieds
        int longest = this->longest();
        int64_t in = next - start;
        if (in > 0) {
            if (sings() && (songIn || songNext >= 0)) {
                if (songNext >= 0 && in % 16 == 0) songPlay(std::min(songNext, songLen - 1));
                else if (songIn && (songAt < songLen && song[songAt].bars ? in % 16 == 0 && in > 16 * song[songAt].from : in % longest == 0)) {
                    if (songAt >= songLen) songAt = songLen - 1;
                    if (song[songAt].bars ? songLeft(next) <= 0 : ++songTurn >= song[songAt].turns) {
                        if (songAt + 1 < songLen) songPlay(songAt + 1); else if (songLoop) songPlay(0); else { songEnd(); return; }
                    } else if (pattern != song[songAt].pattern) { pattern = chainFrom = chainTo = song[songAt].pattern; if (!song[songAt].bars) start = next; }
                }
            } else if (queued >= 0 && in % 16 == 0) {
                pattern = queued; chainFrom = queued; chainTo = queuedTo; queued = -1; start = next;
            } else if (chainTo != chainFrom && in % longest == 0) {
                pattern = pattern >= chainTo || pattern < chainFrom ? chainFrom : pattern + 1; start = next;
            }
        }
        if (planOn && (next - start) % 16 == 0) carry();
        takeAtStep();
        if (!playing) return;
        leave();
        if (roll == 1) rollGo();
        for (int k = 0; k < TR_TRACKS; k++) {
            Track &x = t[k];
            if (x.early == next) { x.early = -1; continue; }
            double off = k == rolls ? 0 : lean(k, next, true);
            if (off > 0) { x.late = next; x.lateAt = at + off; } else dispatch(k, next);
        }
        next++;
    }
    // ceux qui poussent partent avant la grille, sauf si quelque chose y change : là, ils l'attendent
    for (int k = 0; k < TR_TRACKS; k++) {
        double off = lean(k, next, true);
        if (off < 0 && k != rolls && t[k].early != next && pos >= double(next) + ((next - start) & 1 ? g[TR_SWING] * 0.5 : 0) + off && !firm(next)) { dispatch(k, next); t[k].early = next; }
    }
    hush = sings() && songIn && songAt < songLen ? uint8_t((song[songAt].mutes | cuts) & ~(rolls >= 0 ? 1 << rolls : 0)) : 0;
    for (int k = 0; k < TR_TRACKS; k++) {
        Track &x = t[k];
        if (x.again > 0 && pos >= x.againAt) {
            x.again--; x.againAt += x.againEvery;
            fire(k, x.againStep.note, x.againStep.vel / 127.f, float(0.5 * x.againEvery / perBlock()), false, x.againStep.lock, worn(x.againStep));
        }
    }
    arps(pos);
    ticks(pos);
    clockAt(pos);
    seen = pos; pos += inc;
}

/// Un hasard qui ne dépend que de la piste et du pas : la même suite à chaque PLAY. De -1 à 1.
static float chanceAt(int k, int64_t n, int what) {
    uint32_t h = uint32_t(n) * 2654435761u ^ uint32_t(k * 3 + what) * 2246822519u; h ^= h >> 15; h *= 3266489917u; h ^= h >> 13; h *= 668265263u; h ^= h >> 16;
    return float(h & 65535) / 65535 + float(h >> 16) / 65535 - 1;           // le plus souvent près de zéro
}
/// De combien de pas cette piste s'écarte de la grille swinguée. Jamais assez pour passer devant le pas d'à côté.
double Engine::lean(int k, int64_t n, bool even) const {
    const float *p = t[k].p; if (p[TR_PUSH] == 0 && p[TR_SWAY] == 0 && p[TR_HUMAN] == 0) return 0;
    bool odd = (n - start) & 1 && even;
    double swing = odd ? g[TR_SWING] * 0.5 : 0, own = odd ? std::max(0.f, std::min(1.f, g[TR_SWING] + p[TR_SWAY])) * 0.5 : 0;
    double off = std::max(-1.f, std::min(1.f, p[TR_PUSH])) * TR_LEAN + own - swing + std::max(0.f, std::min(1.f, p[TR_HUMAN])) * TR_WOBBLE * chanceAt(k, n, 0);
    return std::max(-0.45 - swing, std::min(0.9 - swing, off));
}
void Engine::carry() { for (int k = 0; k < TR_TRACKS; k++) if (planWhich >> k & 1) t[k].p[TR_MUTE] = planMute >> k & 1; planOn = false; sPlanned = planId; }
void Engine::feel(int k, int64_t n) { float h = t[k].p[TR_HUMAN]; t[k].touch = h > 0 ? 1 + std::min(1.f, h) * 0.3f * chanceAt(k, n, 1) : 1; }
void Engine::dispatch(int k, int64_t n) { t[k].late = -1; feel(k, n); fireStep(k, n); }
/// Quelque chose change-t-il pile à ce pas : le motif, la partie, un passage, une prise, une répétition ?
static const int long_[TR_EXITS] = {0, 16, 16, 16, 32, 32, 8, 16, 8, 4};         // la durée de chaque passage, en pas
bool Engine::firm(int64_t n) {
    int64_t in = n - start;
    if (in <= 0 || roll == 1 || (planOn && in % 16 == 0)) return true;
    if (sings() && (songIn || songNext >= 0)) {
        int l = longest(); if (in % l == 0 || (songNext >= 0 && in % 16 == 0)) return true;
        if (songIn && songAt < songLen && song[songAt].bars && in % 16 == 0) return true;
        if (songIn && songAt < songLen && song[songAt].exit && songLeft(n) == long_[song[songAt].exit]) return true;
    } else if ((queued >= 0 && in % 16 == 0) || (chainTo != chainFrom && in % longest() == 0)) return true;
    return (takePhase == 1 && in % 16 == 0) || (takePhase == 2 && takeTo < 0 && takeBars > 0 && n == takeStep + 16 * int64_t(takeBars));
}

/// Le swing de la grille, étendu à tout instant : un pas sur deux s'étire, le suivant se resserre.
double Engine::swung(double at) const {
    double f = at - double(start), in = f - 2 * std::floor(f / 2);
    return at + (in <= 1 ? in : 2 - in) * g[TR_SWING] * 0.5;
}
void Engine::arpBuild(Arp &a) {
    a.o.order = a.at(TR_ARP_ORDER, TR_ARP_ORDERS - 1); a.o.octaves = std::max(1, a.at(TR_ARP_OCTAVES, 4));
    a.o.np = 0;
    const int8_t *c = kArpChord[a.at(TR_ARP_CHORD, TR_ARP_CHORDS - 1)];
    for (int k = 0; k < a.nh; k++) for (int j = 0; j < 6 && c[j] >= 0; j++) a.o.add(a.held[k] + c[j]);
    if (a.o.np == 1) {                      // une note seule : ce sont les hauteurs du motif qui font l'accord
        a.o.np = 0;
        for (int j = 0, n = a.at(TR_ARP_LENGTH, TR_ARP_STEPMAX); j < n; j++) if (a.s[j].on && a.s[j].spare != 1) a.o.add(a.held[0] + int(a.s[j].note) - 64);
        if (!a.o.np) a.o.add(a.held[0]);
    }
    a.o.build([&] { return rnd(); });
}
/// Une touche, quand l'arpégiateur est en marche.
void Engine::arpKey(int k, int note, int vel) {
    Arp &a = arp[k];
    if (vel > 0) {
        if (a.down[note]) return;
        bool first = a.fingers == 0;
        a.down[note] = true; a.fingers++;
        if (first || a.step) {          // un nouvel accord : il part sur la grille, ou tout de suite si rien ne joue
            a.clear(); a.restart(); t[k].again = 0;
            if (playing) { a.origin = 0; a.tick = int64_t(std::ceil(pos / a.rate() - 0.25)); } else { a.origin = freePos; a.tick = 0; }
        }
        if (a.nh < 16 && std::find(a.held, a.held + a.nh, note) == a.held + a.nh) a.held[a.nh++] = note;
        a.vel = vel;
    } else {
        if (!a.down[note]) return;
        a.down[note] = false; a.fingers--;
        if (a.is(TR_ARP_LATCH) || a.step) return;
        a.nh = int(std::remove(a.held, a.held + a.nh, note) - a.held);
    }
    arpBuild(a);
}
/// Ce que les doigts viennent de jouer, pour RATTRAPER.
void Engine::note(int k, double at, const tr_step &s, bool up, bool arped) { played.push({at, playing ? double(start) : 0, run, playing, k, up, s, arped}); }
void Engine::arpFire(int k, double at) {
    Arp &a = arp[k]; Track &x = t[k];
    int len = std::max(1, a.at(TR_ARP_LENGTH, TR_ARP_STEPMAX)), octs = std::max(1, a.at(TR_ARP_OCTAVES, 4));
    if (a.pos >= len) a.pos %= len;
    if (a.oct >= octs) a.oct = 0;
    bool chord = !a.is(TR_ARP_MODE);
    int here = a.pos, loop = a.loop;
    tr_step s = a.s[here];
    auto lane = [&](int l) -> const tr_step & { int n = a.at(l, TR_ARP_STEPMAX); return n ? a.s[a.count % n] : a.s[here]; };
    s.vel = lane(TR_ARP_LANE_VEL).vel; s.len = lane(TR_ARP_LANE_GATE).len; s.prob = lane(TR_ARP_LANE_PROB).prob; s.ratchet = lane(TR_ARP_LANE_RATCHET).ratchet;
    int note = -1;
    // le pas prend sa note même s'il se tait : le rythme et l'ordre restent alignés
    if (s.on && (s.spare != 1 || held(TR_FILL))) note = chord ? a.o.next([&] { return rnd(); }) : a.held[a.nh - 1] + int(s.note) - 64 + 12 * a.oct;
    bool sounds = note >= 0 && note < 128 && (s.spare < 16 || loop % (s.spare >> 4) == (s.spare & 15) - 1) && (s.prob >= 100 || rnd() * 100 < s.prob);
    // avancer
    a.count++;
    auto wrap = [&] { a.loop++; a.oct = (a.oct + 1) % octs; };
    switch (a.at(TR_ARP_DIR, 3)) {
    case 0: if (++a.pos >= len) { a.pos = 0; wrap(); } break;
    case 1: if (--a.pos < 0) { a.pos = len - 1; wrap(); } break;
    case 2:
        if (len == 1) { wrap(); break; }
        a.pos += a.dir;
        if (a.pos >= len) { a.dir = -1; a.pos = len - 2; } else if (a.pos < 0) { a.dir = 1; a.pos = 1; wrap(); }
        break;
    default:
        a.pos = std::min(len - 1, int(rnd() * len));
        if (a.count % len == 0) { a.loop++; a.oct = std::min(octs - 1, int(rnd() * octs)); }
    }
    sArp[k].store(here, std::memory_order_relaxed);
    if (!sounds) { a.tied = false; return; }
    sNote[k].store(tuned(k, note), std::memory_order_relaxed);
    double rate = a.rate();
    int r = std::max(1, std::min(4, int(s.ratchet)));
    double gate = s.len / 100.0 * std::pow(4.0, a.p[TR_ARP_GATE] * 2 - 1);
    gate = std::max(0.05, std::min(1.0, gate));
    bool tie = s.slide && r == 1;
    if (r > 1) gate = std::min(gate, 0.85) / r;
    if (tie) gate = 1.5;                // assez long pour atteindre le suivant, même avec du swing
    int vel = std::max(1, std::min(127, int(s.vel * a.vel / 100.f + 0.5f)));
    bool slide = a.tied && x.gate;
    a.tied = tie;
    x.again = r - 1; x.againEvery = rate / r; x.againAt = (playing ? pos : freePos) + x.againEvery;
    x.againStep = tr_step{1, uint8_t(note), uint8_t(vel), 100, 1, 0, 4, 0, {-1, -1, -1, -1}};
    if (a.step) std::copy(a.lock, a.lock + TR_LOCKS, x.againStep.lock);
    wear(x.againStep, a.step ? a.chord : x.hand);
    fire(k, float(note), vel / 127.f, float(gate * rate / perBlock()), slide, x.againStep.lock, worn(x.againStep));
    if (!a.step) {
        tr_step w = x.againStep; w.ratchet = uint8_t(r); w.slide = slide; w.len = uint8_t(std::max(1.0, std::min(128.0, std::round((r > 1 ? 0.5 : gate) * rate * 8))));
        this->note(k, at, w, false, true);
    }
    // REC : l'arpège s'écrit dans les pas, une note par pas au plus
    if (playing && rec && !a.step) {
        int64_t q = int64_t(std::floor(at + 0.5));
        if (q >= start && q != a.wrote) {
            a.wrote = q;
            int l = this->len[pattern][k], i = int((q - start) % l);
            tr_step w = x.againStep;
            w.ratchet = uint8_t(r); w.slide = slide; w.len = uint8_t(std::max(1.0, std::min(128.0, std::round((r > 1 ? 0.5 : gate) * rate * 8))));
            steps[pattern][k][i] = w;
            written.push({pattern, k, i, w, 1});
        }
    }
}
void Engine::arps(double now) {
    for (int k = 0; k < TR_TRACKS; k++) {
        Arp &a = arp[k]; Track &x = t[k];
        if (!playing && x.again > 0 && now >= x.againAt) {
            x.again--; x.againAt += x.againEvery;
            fire(k, x.againStep.note, x.againStep.vel / 127.f, float(0.5 * x.againEvery / perBlock()), false, x.againStep.lock, worn(x.againStep));
        }
        if (!a.is(TR_ARP_ON) || a.nh == 0) { if (sArp[k] >= 0) { sArp[k] = -1; sNote[k] = -1; } continue; }
        double rate = a.rate();
        bool even = a.at(TR_ARP_RATE, 5) != 2 && a.at(TR_ARP_RATE, 5) != 4;        // les triolets ne swinguent pas
        for (;;) {
            double at = a.origin + double(a.tick) * rate;
            if (a.step && at >= a.until - 1e-6) { a.clear(); break; }
            double off = playing ? lean(k, int64_t(std::floor(at + 1e-6)), even) : 0;
            if (now < (playing && even ? swung(at) : at) + off) break;
            a.tick++;
            if (now - at - std::max(0.0, off) > rate) continue;                                          // en retard d'un pas entier : on le saute
            if (playing) feel(k, int64_t(std::floor(at + 1e-6))); else x.touch = 1;
            arpFire(k, at);
        }
    }
}

/// Une note jouée à la main : elle sonne tout de suite, et s'écrit au pas le plus proche si REC tourne.
void Engine::live(int k, int note, int vel) {
    if (!playing) hush &= ~(1 << k);        // à l'arrêt, les doigts réveillent une piste que le morceau faisait taire
    Track &x = t[k];
    if (arp[k].is(TR_ARP_ON) && !(vel == 0 && x.held == note)) { arpKey(k, note, vel); return; }
    if (vel > 0) {
        bool legato = x.held >= 0;
        x.held = note; x.again = 0; x.touch = 1;
        fire(k, note, vel / 127.f, -1, legato && x.p[TR_GLIDE] > 0.02f, nullptr, x.hand);
        x.heldStep = -1;
        { tr_step s = {1, uint8_t(note), uint8_t(vel), 100, 1, 0, 4, 0, {-1, -1, -1, -1}}; wear(s, x.hand); this->note(k, playing ? pos : freePos, s, false, false); }
        if (playing && rec) {
            int64_t q = std::max(start, int64_t(std::floor(pos + 0.5)));
            int l = len[pattern][k];
            x.heldStep = int((q - start) % l); x.heldPattern = pattern; x.heldFrom = pos;
            tr_step s = {1, uint8_t(note), uint8_t(vel), 100, 1, 0, 4, 0, {-1, -1, -1, -1}}; wear(s, x.hand);
            steps[pattern][k][x.heldStep] = x.heldWrite = s;
            if (x.late == q) x.late = -1;            // le pas qui attendait vient d'être rejoué à la main
            if (q >= next) x.skip = q;
            written.push({pattern, k, x.heldStep, s, 0});
        }
    } else if (x.held == note) {
        x.held = -1; x.gate = false;
        { tr_step s = {}; s.note = uint8_t(note); this->note(k, playing ? pos : freePos, s, true, false); }
        if (x.heldStep >= 0) {
            x.heldWrite.len = uint8_t(std::min(128.0, std::max(1.0, std::round((pos - x.heldFrom) * 8))));
            steps[x.heldPattern][k][x.heldStep] = x.heldWrite;
            written.push({x.heldPattern, k, x.heldStep, x.heldWrite, 0});
            x.heldStep = -1;
        }
    }
}

/// Une touche à tenir vient de s'enfoncer ou de remonter.
void Engine::turned(int w, bool on) {
    if (w == TR_ROLL) { if (on) { if (playing) roll = 1; else rollGo(); } else roll = roll == 2 ? 3 : roll == 1 ? 0 : roll; }
    if (w == TR_TAPE) { if (on) { tape = 1; tapeN = 0; tapePos = 0; tapeMix = 1; } else if (tape) tape = 2; }
}
void Engine::lend(int mask) {
    for (int w = 0; w < TR_HOLDS; w++) { bool was = held(w); lent = (lent & ~(1 << w)) | (mask & 1 << w); if (held(w) != was) turned(w, !was); }
}
/// La piste qui roule : la caisse, à défaut une autre percussion qui joue dans ce motif. Une piste muette au mélangeur ne roule pas.
int Engine::roller() const {
    for (int want : {22, 18, 17, 23}) for (int k = 0; k < TR_TRACKS; k++) {
        if (int(t[k].p[TR_ENGINE] + 0.5f) != want || t[k].p[TR_MUTE] > 0.5f || t[k].p[TR_HOLD] > 0.5f) continue;
        for (int i = 0; i < len[pattern][k]; i++) if (steps[pattern][k][i].on) return k;
    }
    return -1;
}
/// Avant de jouer le pas `next` : la partie finit-elle, et comment ?
void Engine::leave() {
    int now = 0, mask = 0;
    if (sings() && songIn && songNext < 0 && songAt < songLen) {
        remain = songLeft(next);
        if (remain <= long_[song[songAt].exit]) now = song[songAt].exit;
    }
    bool fresh = now != passage || (now && next == start + 16 * song[songAt].from);
    if (now == TR_EXIT_SNARE) { if (fresh) rolls = roller(); if (rolls < 0) mask = 1 << TR_ROLL; } else rolls = -1;
    cuts = 0;
    if (now == TR_EXIT_KICK) for (int k = 0; k < TR_TRACKS; k++) if (int(t[k].p[TR_ENGINE] + 0.5f) == 21) cuts |= 1 << k;
    if (now == TR_EXIT_HUSH) cuts = 255;
    if (now == TR_EXIT_OPEN) { if (fresh || openFor <= 0) openFor = remain; openTo = double(next + remain); } else openFor = 0;
    if (now == TR_EXIT_FILL) mask = 1 << TR_FILL;
    if (now == TR_EXIT_CLOSE) mask = 1 << TR_SWEEP;
    if (now == TR_EXIT_ECHO) mask = 1 << TR_THROW;
    if (now == TR_EXIT_ROLL) mask = 1 << TR_ROLL;
    if (now == TR_EXIT_TAPE) mask = 1 << TR_TAPE;
    passage = now;
    lend(mask);
}

void Engine::handle(const Cmd &c) {
    switch (c.kind) {
    case SET: t[c.a].p[c.b] = c.f; break;
    case TWIN: if (c.b == TR_ENGINE && c.f < 0) for (Extra &y : t[c.a].two.more) { y.gate = false; y.soon = -1; y.wait = 0; y.amp = 0; } t[c.a].twin[c.b] = c.f; break;
    case HAND: t[c.a].hand = c.b | c.c << 8; break;
    case GLOBAL:
        g[c.b] = c.f;
        if (link && c.b == TR_TEMPO && std::fabs(lk_tempo() - c.f) > 0.005) lk_set_tempo(c.f, host + kTakeLead * perFrame);
        break;
    case WAV: { Osc &x = c.b ? t[c.a].two : static_cast<Osc &>(t[c.a]); if (x.wave) spent.push(x.wave); x.wave = c.wave; x.deck.clear(); for (Extra &y : x.more) y.deck.clear(); break; }
    case STEP: steps[c.a][c.b][c.c] = c.s; break;
    case LENGTH: len[c.a][c.b] = uint8_t(c.c); break;
    case REC: rec = c.a; break;
    case HOLD:
        if (bool was = held(c.a); hold[c.a] = c.b, held(c.a) != was) turned(c.a, !was);
        break;
    case NOTE: if (!playing && lent) lend(0); live(c.a, c.b, c.c); break;
    case TASTE: if (!playing && lent) lend(0); if (!playing) hush &= ~(1 << c.a); if (c.c > 0) { t[c.a].touch = 1; if (!arp[c.a].playing()) fire(c.a, c.b, c.c / 127.f, -1, false, nullptr, t[c.a].hand); } else if (!arp[c.a].playing() && t[c.a].held < 0) t[c.a].gate = false; break;
    case ARP: {
        Arp &a = arp[c.a];
        if (c.f == a.p[c.b]) break;
        double was = a.rate(), now = playing ? pos : freePos;
        a.p[c.b] = c.f;
        if (c.b == TR_ARP_ON) { a.clear(); std::fill(a.down, a.down + 128, false); a.fingers = 0; if (t[c.a].held < 0) { t[c.a].again = 0; t[c.a].gate = false; } }
        if (c.b == TR_ARP_LATCH && !a.is(TR_ARP_LATCH) && !a.step)     // ce que plus aucun doigt ne tient s'arrête
            a.nh = int(std::remove_if(a.held, a.held + a.nh, [&](int n) { return !a.down[n]; }) - a.held);
        if (c.b == TR_ARP_RATE && was != a.rate()) a.tick = int64_t(std::ceil((now - a.origin) / a.rate()));
        if (c.b == TR_ARP_ORDER) a.o.restart();
        arpBuild(a);
        break;
    }
    case ARPSTEP: arp[c.a].s[c.b] = c.s; arpBuild(arp[c.a]); break;
    case MIDI_MODE:
        outNotes = c.a; outClock = c.b;
        if (f.on != bool(c.c)) { std::memset(static_cast<void *>(&f), 0, sizeof f); f.on = c.c; f.spp = -1; }
        break;
    case LINK: link = c.a; others = link && playing; if (link) { lk_capture(); others = lk_playing(); shift = 0; if (playing) lk_align(pos / 4, host + kTakeLead * perFrame); } break;
    case REALTIME: realtime(c.a, c.b, c.host); break;
    case PLAY:
        if (bool(c.a) == playing) break;
        playing = c.a; run++;
        passage = cuts = 0; rolls = -1; openFor = 0; lend(ending ? lent & (1 << TR_TAPE | 1 << TR_SWEEP) : 0);
        if (!playing) roll = roll == 2 ? 3 : 0; else if (held(TR_ROLL)) roll = 1;      // STOP arrête aussi la répétition
        outTick = playing ? 0 : int64_t(std::ceil(freePos * 6));
        if (outClock && !f.on && !playing && !announce) emit(kTakeLead, 1, 0xFC);
        announce = playing;
        if (playing) f.tick = 0;
        if (playing) {
            pos = 0; next = start = 0; shift = 0; hush = 0; songIn = false; songNext = -1;
            if (sings()) songPlay(f.on ? 0 : std::min(songFrom, songLen - 1));
            if (link) {         // à plusieurs, on attend le début de mesure : d'ici là, pos est négatif
                double at = host + kTakeLead * perFrame;
                if (c.b) lk_join(); else { lk_play(at); others = lk_shares_start(); }
                pos = lk_beat(at) * 4; outTick = int64_t(std::ceil(pos * 6 - 1e-6));
            }
            for (auto &x : t) { x.lfo[0] = x.lfo[1] = 0; x.turns[0] = x.turns[1] = 0; x.again = 0; x.skip = x.late = x.early = -1; x.touch = 1; }
            for (Arp &a : arp) { if (a.step) a.clear(); a.origin = 0; a.tick = 0; a.restart(); }
        } else {
            songIn = false; songNext = -1;
            if (link && !c.b) { lk_stop(host + kTakeLead * perFrame); if (lk_shares_start()) others = false; }
            if (takePhase == 1) takePhase = 0;
            if (takePhase == 2 && takeTo < 0) takeStop(clock + kTakeLead, true);
            for (Arp &a : arp) {        // un accord maintenu s'arrête avec la lecture ; un accord tenu continue
                if (a.step || a.fingers == 0) a.clear();
                a.nh = a.fingers ? int(std::remove_if(a.held, a.held + a.nh, [&](int n) { return !a.down[n]; }) - a.held) : 0;
                a.origin = freePos; a.tick = 0; a.restart(); arpBuild(a);
            }
            for (auto &x : t) { x.again = 0; x.late = x.early = -1; x.touch = 1; x.heldStep = -1; if (x.held < 0) x.gate = false; }
            if (queued >= 0) { pattern = queued; chainFrom = queued; chainTo = queuedTo; queued = -1; }
            if (planOn) carry();
        }
        break;
    case TAKE: takePhase = takeShown = 1; takeBars = c.a; takeHalt = c.b; takeStems = c.c; takeCut = false; takeFrom = takeTo = -1; break;
    case TAKE_END:
        if (takePhase == 1) takePhase = 0;
        else if (takePhase == 2 && takeTo < 0) {
            if (c.a || !playing) takeStop(clock, true);
            else takeBars = int(std::max<int64_t>(1, (next - takeStep + 15) / 16));
        }
        break;
    case SONG_PART: song[c.a] = {uint8_t(c.b), uint8_t(c.c & 255), uint8_t(uint16_t(c.c) >> 8), uint8_t(c.f), 0, 0}; break;
    case SONG_SPAN: song[c.a].bars = c.b; song[c.a].from = c.b ? c.c : 0; break;
    case SONG_SET: {
        bool was = sings();
        songLen = c.a; songOn = c.b; songLoop = c.c; songFrom = std::max(0, std::min(songFrom, songLen - 1));
        if (was && !sings()) { songIn = false; songNext = -1; if (playing) hush = 0; chainFrom = chainTo = pattern; }
        if (!was && sings() && playing) { songNext = songFrom; queued = -1; }
        break;
    }
    case SONG_GO:
        if (c.a >= songLen) break;
        songFrom = c.a;
        if (!playing) { pattern = chainFrom = chainTo = song[c.a].pattern; queued = -1; }
        else if (songOn) songNext = c.a;
        else handle({PATTERN, song[c.a].pattern, song[c.a].pattern, 0, 0, {}});
        break;
    case MOTION: {
        float *v = path[c.a >> 3][c.a & 7][c.b]; v[c.c] = c.f;
        uint64_t &m = moves[c.a >> 3][c.a & 7], bit = 1ull << c.b;
        m = std::any_of(v, v + TR_STEPS, [](float x) { return x > TR_NO_POINT / 2; }) ? m | bit : m & ~bit;
        break;
    }
    case MOTION_LENGTH: span[c.a >> 3][c.a & 7][c.b] = uint8_t(c.c); break;
    case TOUCH: touched[c.a] = c.c ? touched[c.a] | 1ull << c.b : touched[c.a] & ~(1ull << c.b); break;
    case AIM:
        if (c.f > TR_NO_POINT / 2) { aim[c.a][c.b] = c.f; aims[c.a] |= 1ull << c.b; } else aims[c.a] &= ~(1ull << c.b);
        break;
    case RIDE: {
        float *v = ride[c.a]; v[c.c] = c.f;
        bool any = std::any_of(v, v + TR_STEPS, [](float x) { return x > TR_NO_POINT / 2; });
        rides = uint16_t(any ? rides | 1 << c.a : rides & ~(1 << c.a));
        break;
    }
    case RIDE_LENGTH: rideSpan[c.a] = uint8_t(c.c); break;
    case RIDE_TOUCH: rideHeld = c.c; break;
    case CHORDAL: chordal = c.a; tonic = c.b; break;
    case SCALE: pitches = c.a; unscaled = c.b; break;
    case SONG_MOVED: songAt = c.a; songFrom = c.b; break;
    case PLAN:
        planWhich = c.a & 255; planMute = c.a >> 8 & 255; planId = c.c; planOn = true;
        if (c.b >= 0) handle({PATTERN, c.b, c.b, 0, 0, {}});
        if (!playing) carry();
        break;
    case PATTERN:
        if (!playing) { pattern = chainFrom = c.a; chainTo = c.b; queued = -1; }
        else if (c.a == pattern) { chainFrom = c.a; chainTo = c.b; queued = -1; }
        else { queued = c.a; queuedTo = c.b; }
        break;
    }
}

void Engine::drain() {
    Cmd c;
    while (uiQ.pop(c)) handle(c);
    while (midiQ.pop(c)) handle(c);
}

/// Une ligne de points à `ph` pas de son début : une droite d'un point au suivant, `home` là où il n'y en a pas.
static float along(const float *v, int n, double ph, float home) {
    int a = std::min(n - 1, int(ph)), b = (a + 1) % n;
    float x = v[a] > TR_NO_POINT / 2 ? v[a] : home, y = v[b] > TR_NO_POINT / 2 ? v[b] : home;
    return x + (y - x) * float(ph - a);
}
/// MACRO en cet instant : la main, ou la ligne du motif. Lissé sur quelques millisecondes : rien ne saute.
void Engine::drift() {
    float want = g[TR_MACRO];
    if (playing && !rideHeld && rides >> pattern & 1) { int n = rideSpan[pattern]; want = along(ride[pattern], n, std::fmod(std::max(0.0, pos - double(start)), double(n)), want); }
    want = std::max(0.f, std::min(1.f, want));
    mac += (want - mac) * 0.03f;
    if (std::fabs(want - mac) < 1e-4f) mac = want;
}
/// Les réglages de la piste en cet instant : ceux de la façade, ou ceux que le motif fait bouger.
const float *Engine::moved(int k, float *q) {
    uint64_t m = playing ? moves[pattern][k] & ~touched[k] : 0, far = mac > 0 ? aims[k] : 0;
    if (!m && !far) return t[k].p;
    std::copy(t[k].p, t[k].p + TR_PARAMS, q);
    double at = std::max(0.0, pos - double(start));
    for (int i = 0; i < TR_PARAMS; i++) {
        if (!(m >> i & 1)) continue;
        int n = span[pattern][k][i]; double ph = std::fmod(at, double(n));
        q[i] = along(path[pattern][k][i], n, ph, q[i]);
    }
    if (far) for (int i = 0; i < TR_PARAMS; i++) q[i] = toward(k, i, q[i]);
    return q;
}

/// Les autres voix de l'accord, ajoutées dans `out` et `aux`. Faux s'il n'y en a aucune : la piste sonne alors exactement comme avant.
bool Engine::chord(int k, Osc &o, const float *p, plaits::Patch a, plaits::Modulations m, bool own, float *out, float *aux) {
    Track &x = t[k];
    int g = a.engine; bool beat = &o != &x && (g == 17 || g == 18 || (g >= 21 && g != TR_WAV));       // un second son qui frappe ne joue pas l'accord
    bool on = beat ? false : x.own ? (x.own - 1) % TR_CHORDS > 0 : p[TR_CHORD] > 0.5f, many = false, fell = o.sounding && !x.gate; o.sounding = x.gate;
    float base = a.note - x.note, sum = 1, ease = 1 - std::exp(-float(B) / SR / (0.005f * std::pow(100.f, p[TR_GLIDE]) / 3));
    int gap = int(strummed(x, p) * 0.08f * SR / B);
    std::fill(out, out + B, 0.f); std::fill(aux, aux + B, 0.f);
    auto hush = [&](Extra &c, double at) { int n = c.sent; c.sent = -1; if (n >= 0 && !rings(k, n)) emit(at, 3, 0x80 | k, n); };
    for (int j = 0; j < TR_VOICES - 1; j++) {
        Extra &c = o.more[j];
        bool mine = on && j + 1 < x.voices;
        if (!mine && c.amp == 0) { if (c.sent >= 0) hush(c, 0); continue; }
        if (!mine) { c.soon = -1; c.wait = 0; }
        c.amp += ((mine ? 1 : 0) - c.amp) * 0.2f;
        if (!mine && c.amp < 1e-3f) { c.amp = 0; c.gate = false; c.chip = 0; hush(c, 0); continue; }
        many = true; sum += c.amp * c.amp;
        if (c.soon >= 0 && c.soon-- == 0) { c.next = c.want; c.nextOut = c.wantOut; c.slide = c.tie; c.wait = kLead; if (!c.tie) c.low = 2; c.gate = true; }
        if (c.wait > 0 && --c.wait == 0) {
            c.target = c.next; if (!c.slide) c.note = c.target;
            if (!c.slide && a.engine == TR_WAV) c.deck.start(o.cueFrom, o.cueSpan, wavGain(x), o.cueSeed + j + 1);
            c.chip = 1;
            int n = std::max(0, std::min(127, c.nextOut));
            if (!(c.slide && c.sent == n)) {
                hush(c, 0);
                if (outNotes && !quiet(k) && &o == &x) { if (rings(k, n)) emit(0, 3, 0x80 | k, n); emit(0, 3, 0x90 | k, n, std::max(1, std::min(127, int(x.vel * 127 + 0.5f)))); c.sent = n; }
            }
        }
        c.note += (c.target - c.note) * ease;
        // elle s'arrête avec sa piste, du même retard qu'à son départ
        if (fell) c.fall = gap * (j + 1);
        float trig = c.gate && c.low == 0 ? 1.f : 0.f;
        if (c.low > 0) c.low--;
        if (c.fall >= 0 && c.fall-- == 0) c.gate = false;
        if (!c.gate && c.wait == 0 && c.sent >= 0) hush(c, kTakeLead);
        float level = c.gates[kLead - 3];
        std::copy_backward(c.gates, c.gates + kLead - 1, c.gates + kLead); c.gates[0] = trig;
        if (a.engine == TR_WAV) {
            if (o.wave) {
                float s[plaits::kMaxBlockSize] = {}, r[plaits::kMaxBlockSize] = {};
                spin(*o.wave, c.deck, pace(o, p), c.note + base - TR_WAV_ROOT, p[TR_HOLD] > 0.5f, level > 0.5f, a.timbre, a.decay, o.aux > 1e-4f || p[TR_AUX] > 0, p[TR_AUX] > 0.5f, {grain(p), a.morph, a.harmonics, p[TR_AUX]}, s, r);
                for (int i = 0; i < B; i++) { out[i] += s[i] * c.amp * 32768; aux[i] += r[i] * c.amp * 32768; }
            }
            continue;
        }
        float chip = 1;
        if (a.engine == 7) {            // la puce : son propre déclin, rapporté à celui de la piste, qui sera appliqué ensuite
            if (p[TR_HOLD] < 0.5f || level < 0.5f) c.chip *= std::exp(-float(B) / SR / (0.02f * std::pow(60.f, a.decay)));
            chip = std::min(50.f, c.chip / std::max(1e-6f, o.chip));
        }
        if (c.gate) c.still = 0; else if (c.still > 400) continue;          // éteinte depuis un dixième de seconde : rien à calculer
        a.note = c.note + base; m.trigger = trig; if (!own) m.level = level;
        plaits::Voice::Frame f[plaits::kMaxBlockSize];
        c.voice.Render(a, m, f, B);
        int top = 0; for (int i = 0; i < B; i++) { out[i] += f[i].out * c.amp * chip; aux[i] += f[i].aux * c.amp * chip; top = std::max(top, std::max(std::abs(int(f[i].out)), std::abs(int(f[i].aux)))); }
        c.still = c.gate || top > 2 ? 0 : c.still + 1;
    }
    o.norm = 1 / std::sqrt(sum);
    return many;
}

/// LE FONDU : un bloc du second oscillateur, avec ses voix, et la force que la note lui donne.
/// Les verrous, les LFO, les mouvements et MACRO le poussent comme le premier : de la même distance.
void Engine::twin(int k, const float *now, const float *mod, bool cue, float trig, float level, float *y, float &gain) {
    Track &x = t[k]; Osc &o = x.two;
    float p[TR_PARAMS];
    for (int i = 0; i < TR_PARAMS; i++) {
        bool own = (unsigned long long)(TR_VOICED) >> i & 1;
        p[i] = own ? x.twin[i] : now[i];
        if (own && now != x.p && (unsigned long long)(TR_MOVING) >> i & 1) { bool both = i == TR_FM_AMT || i == TR_TIMBRE_AMT || i == TR_MORPH_AMT; p[i] = std::max(both ? -1.f : 0.f, std::min(1.f, p[i] + now[i] - x.p[i])); }
    }
    auto val = [&](int i) { return x.lock[i] >= 0 ? x.lock[i] : p[i]; };
    auto unit = [](float v) { return std::max(0.f, std::min(1.f, v)); };
    int engine = int(p[TR_ENGINE] + 0.5f);
    plaits::Patch a;
    a.note = x.note + now[TR_TUNE] + x.shift + kTuning + mod[3];
    a.harmonics = unit(val(TR_HARM) + mod[2]); a.timbre = unit(val(TR_TIMBRE) + mod[0]); a.morph = unit(val(TR_MORPH) + mod[1]);
    a.frequency_modulation_amount = p[TR_FM_AMT]; a.timbre_modulation_amount = p[TR_TIMBRE_AMT]; a.morph_modulation_amount = p[TR_MORPH_AMT];
    a.engine = engine; a.decay = val(TR_DECAY); a.lpg_colour = p[TR_COLOR];
    plaits::Modulations m;
    std::memset(static_cast<void *>(&m), 0, sizeof m);
    m.trigger = trig; m.trigger_patched = true;
    if (cue) o.chip = 1;
    float chip = 1, n0 = o.norm;
    if (enveloped(engine)) { float v = std::min(1.f, x.vel); m.level_patched = true; m.level = 0.3f * v / (1.3f - v); gain = 0.35f + 0.65f * x.velNow; }
    else {
        m.level_patched = p[TR_HOLD] > 0.5f; m.level = level; gain = x.velNow * (0.4f + 0.6f * x.velNow);
        if (engine == 7) { if (p[TR_HOLD] < 0.5f || level < 0.5f) o.chip *= std::exp(-float(B) / SR / (0.02f * std::pow(60.f, a.decay))); chip = o.chip; }
    }
    plaits::Voice::Frame f[plaits::kMaxBlockSize];
    bool wav = engine == TR_WAV; float wo[plaits::kMaxBlockSize] = {}, wa[plaits::kMaxBlockSize] = {}, yo[plaits::kMaxBlockSize], ya[plaits::kMaxBlockSize];
    if (wav) {
        gain = 1;
        if (o.wave) {
            if (cue) {
                int cuts = grain(p) ? 1 : tr_wav_cuts[std::min(TR_WAV_CUTS - 1, int(a.harmonics * TR_WAV_CUTS))]; double n = o.wave->n;
                if (cuts > 1) { o.cueSpan = n / cuts; o.cueFrom = o.cueSpan * std::min(cuts - 1, int(a.morph * cuts)); } else { o.cueFrom = std::min(n - 1, std::floor(n * a.morph * 0.999)); o.cueSpan = n - o.cueFrom; }
                o.cueSeed = (playing ? uint32_t(int64_t((pos - double(start)) * 8)) : hits[k].load()) * 8 + k * 7919 + 4; o.deck.start(o.cueFrom, o.cueSpan, wavGain(x), o.cueSeed);
            }
            o.deck.bend *= std::exp(-float(B) / SR / (0.01f * std::pow(100.f, a.decay)));
            a.note += p[TR_FM_AMT] * o.deck.bend * 24 - kTuning;
            spin(*o.wave, o.deck, pace(o, p), a.note - TR_WAV_ROOT, p[TR_HOLD] > 0.5f, level > 0.5f, a.timbre, a.decay, o.aux > 1e-4f || p[TR_AUX] > 0, p[TR_AUX] > 0.5f, {grain(p), a.morph, a.harmonics, p[TR_AUX]}, wo, wa);
        }
    } else { if (!o.deck.quiet()) { o.deck.clear(); for (Extra &c : o.more) c.deck.clear(); } o.voice.Render(a, m, f, B); }
    bool many = chord(k, o, p, a, m, enveloped(engine), yo, ya);
    o.aux += (p[TR_AUX] - o.aux) * 0.1f;
    for (int i = 0; i < B; i++) {
        y[i] = wav ? wo[i] + (wa[i] - wo[i]) * o.aux : (f[i].out + (f[i].aux - f[i].out) * o.aux) / 32768.f;
        if (many) y[i] = (y[i] + (yo[i] + (ya[i] - yo[i]) * o.aux) / 32768.f) * (n0 + (o.norm - n0) * float(i + 1) / B);
        y[i] *= chip;
    }
}

/// BÉGAYER, à chaque pas : faut-il attraper un morceau, en changer la taille, ou rendre la main ?
/// Un nouveau morceau est pris à chaque temps, ou dès que le précédent s'avère muet. `sway` : ce qu'ajoutent les LFO.
void Engine::stammer(int k, float sway) {
    Track &x = t[k];
    int64_t at = clock + kTakeLead;
    if (playing != x.was) { x.was = playing; x.cell = -1; if (x.loop) { x.turn = at; x.chop = 0; } if (!playing) { x.born = freePos; return; } }
    int64_t cell = int64_t(std::floor(playing ? seen : seen - x.born)), base = playing ? cell - start : cell;
    if (cell == x.cell) return;
    x.cell = cell;
    // la valeur écrite pour ce pas, sans glisser vers la suivante
    float v = x.p[TR_STUTTER];
    if (playing && base >= 0 && moves[pattern][k] & ~touched[k] & 1ull << TR_STUTTER) { float w = path[pattern][k][TR_STUTTER][base % span[pattern][k][TR_STUTTER]]; if (w > TR_NO_POINT / 2) v = w; }
    v = toward(k, TR_STUTTER, v);
    int want = std::max(0, std::min(TR_STUTTERS - 1, int(std::lround(v + sway * (TR_STUTTERS - 1)))));
    if (!want) { if (x.loop) { x.turn = at; x.chop = 0; } return; }
    double step = B / std::max(1e-9, inc > 0 ? inc : perBlock()), size = std::max(3.0 * kFade, std::min(kGrab / 5.0, step * tr_stutter_steps[want]));
    double had = double(at - x.from);
    bool grabs = !x.loop || (base % 4 + 4) % 4 == 0 || (had >= x.size - 2 * B && x.caught < 1e-3f) || (want != x.chop && size > had + 2 * B);
    if (!grabs && want == x.chop) return;
    x.turn = at; x.fresh = grabs; x.size2 = size; x.chop = want;
}
/// Un échantillon du bégaiement : `y` est le son en direct, gardé de côté au passage.
float Engine::caught(Track &x, int k, int i, float y, float gain) {
    const int M = kGrab - 1; int64_t now = clock + i;
    float *b = grab[k];
    if (now == x.turn) {
        x.turn = -1; x.loop = x.chop != 0;
        if (x.loop) { if (x.fresh) { x.from = now; x.caught = 0; } x.anchor = now; x.size = x.size2; }
    }
    b[now & M] = y;
    float s = y;
    if (x.loop) {
        if (double(now - x.from) < x.size) x.caught = std::max(x.caught, std::fabs(y * gain));
        int n = int(x.size), j = int(std::fmod(double(now - x.anchor), x.size));
        s = b[(x.from + j) & M];
        // la fin du morceau rejoint ce qui précède son début : la boucle ne claque pas
        if (j > n - kFade) { float a = std::min(1.f, float(j - n + kFade) / kFade); s += (b[(x.from + j - n) & M] - s) * a; }
    }
    if (x.turn >= 0 && now >= x.turn - kFade && x.loop) {
        float to = x.chop && !x.fresh ? b[(x.from + now - x.turn) & M] : y, a = float(now - x.turn + kFade + 1) / (kFade + 1);
        s += (to - s) * a;
    }
    return s;
}

void Engine::voice(int k, float *l, float *r, float *dl, float *rv) {
    Track &x = t[k];
    float q[TR_PARAMS]; const float *p = moved(k, q); bool cue = false;
    if (x.wait > 0 && --x.wait == 0) {
        cue = !x.nextSlide;
        x.target = x.nextNote; x.vel = x.nextVel; x.shift = x.nextShift;
        sHeard[k].store(int(std::lround(x.target + p[TR_TUNE])), std::memory_order_relaxed);
        sForm[k].store(x.own, std::memory_order_relaxed);
        if (!x.nextSlide) x.note = x.target;
        std::copy(x.nextLock, x.nextLock + TR_LOCKS, x.lock);
        x.chip = 1;
        int n = std::max(0, std::min(127, x.nextOut)), was = sent[k];
        bool out = outNotes && !quiet(k), tie = x.nextSlide && was >= 0;
        if (was >= 0 && !(tie && out)) { sent[k] = -1; if (!rings(k, was)) emit(0, 3, 0x80 | k, was); }
        if (out && !(tie && was == n)) {
            sent[k] = -1; if (rings(k, n)) emit(0, 3, 0x80 | k, n);                    // une voix de l'accord la tenait déjà
            emit(0, 3, 0x90 | k, n, std::max(1, std::min(127, int(x.vel * 127 + 0.5f))));
            if (tie && !rings(k, was)) emit(0, 3, 0x80 | k, was);                                     // liée : la nouvelle note part avant que l'ancienne finisse
            sent[k] = n;
        }
        if (k == 0 && !quiet(k)) duckEnv = 1;
    }
    // le glissé : de 5 ms à 0,5 s
    x.note += (x.target - x.note) * (1 - std::exp(-float(B) / SR / (0.005f * std::pow(100.f, p[TR_GLIDE]) / 3)));
    x.velNow += (x.vel - x.velNow) * 0.35f;

    float trig = x.gate && x.low == 0 ? 1.f : 0.f;
    if (x.low > 0) x.low--;
    if (x.gate && x.gateLeft >= 0 && (x.gateLeft -= 1) < 0) x.gate = false;
    if (!x.gate && x.wait == 0 && sent[k] >= 0) { int n = sent[k]; sent[k] = -1; if (!rings(k, n)) emit(kTakeLead, 3, 0x80 | k, n); }
    float level = x.gates[kLead - 3];
    std::copy_backward(x.gates, x.gates + kLead - 1, x.gates + kLead);
    x.gates[0] = trig;

    // les deux LFO s'ajoutent quand ils visent la même chose ; sur le niveau, ils se multiplient
    float mod[TR_LFO_DESTS] = {}, swell = 1;
    for (int i = 0; i < 2; i++) {
        static const int at[2][4] = {{TR_LFO_RATE, TR_LFO_AMT, TR_LFO_DEST, TR_LFO_SHAPE}, {TR_LFO2_RATE, TR_LFO2_AMT, TR_LFO2_DEST, TR_LFO2_SHAPE}};
        int di = std::max(0, std::min(TR_LFO_RATES - 1, int(std::lround(p[at[i][0]])) + TR_LFO_LONG));
        x.lfo[i] += perBlock() / tr_lfo_steps[di];
        if (double n = std::floor(x.lfo[i])) { x.lfo[i] -= n; x.turns[i] += int(n); }
        lfoAt[k][i].store(x.turns[i] + x.lfo[i], std::memory_order_relaxed);
        float amt = p[at[i][1]];
        if (amt == 0) continue;
        float w = tr_lfo(int(p[at[i][3]] + 0.5f), x.turns[i], x.lfo[i], k, i) * amt;
        int dest = std::max(0, std::min(TR_LFO_DESTS - 1, int(p[at[i][2]] + 0.5f)));
        if (dest == 5) swell *= 1 - 0.5f * amt + 0.5f * w;
        else mod[dest] += dest == 3 ? w * std::fabs(amt) * 12 : dest == 4 ? w * 0.6f : dest == 6 || dest == 8 ? w : w * 0.5f;
    }
    stammer(k, mod[8]);
    auto val = [&](int i) { return x.lock[i] >= 0 ? x.lock[i] : p[i]; };
    auto unit = [](float v) { return std::max(0.f, std::min(1.f, v)); };

    int engine = int(p[TR_ENGINE] + 0.5f);
    plaits::Patch a;
    a.note = x.note + p[TR_TUNE] + kTuning + mod[3];
    a.harmonics = unit(val(TR_HARM) + mod[2]);
    a.timbre = unit(val(TR_TIMBRE) + mod[0]);
    a.morph = unit(val(TR_MORPH) + mod[1]);
    a.frequency_modulation_amount = p[TR_FM_AMT];
    a.timbre_modulation_amount = p[TR_TIMBRE_AMT];
    a.morph_modulation_amount = p[TR_MORPH_AMT];
    a.engine = engine; a.decay = val(TR_DECAY); a.lpg_colour = p[TR_COLOR];

    plaits::Modulations m;
    std::memset(static_cast<void *>(&m), 0, sizeof m);
    m.trigger = trig; m.trigger_patched = true;
    float gain;
    if (enveloped(engine)) {            // la vélocité entre dans le moteur par son accent
        float v = std::min(1.f, x.vel);
        m.level_patched = true; m.level = 0.3f * v / (1.3f - v);
        gain = 0.35f + 0.65f * x.velNow;
    } else {
        m.level_patched = p[TR_HOLD] > 0.5f; m.level = level;
        gain = x.velNow * (0.4f + 0.6f * x.velNow);
        if (engine == 7) {              // la puce peut sonner sans fin : elle suit ici DECAY et la tenue, comme les autres
            if (p[TR_HOLD] < 0.5f || level < 0.5f) x.chip *= std::exp(-float(B) / SR / (0.02f * std::pow(60.f, a.decay)));
            gain *= x.chip;
        }
    }
    plaits::Voice::Frame f[plaits::kMaxBlockSize];
    bool wav = engine == TR_WAV; float wo[plaits::kMaxBlockSize] = {}, wa[plaits::kMaxBlockSize] = {};
    if (wav) {
        gain = 1;                       // la force est prise au départ de chaque note : celle d'avant garde la sienne
        if (x.wave) {
            if (cue) {
                int cuts = grain(p) ? 1 : tr_wav_cuts[std::min(TR_WAV_CUTS - 1, int(a.harmonics * TR_WAV_CUTS))]; double n = x.wave->n;
                if (cuts > 1) { x.cueSpan = n / cuts; x.cueFrom = x.cueSpan * std::min(cuts - 1, int(a.morph * cuts)); } else { x.cueFrom = std::min(n - 1, std::floor(n * a.morph * 0.999)); x.cueSpan = n - x.cueFrom; }
                x.cueSeed = (playing ? uint32_t(int64_t((pos - double(start)) * 8)) : hits[k].load()) * 8 + k * 7919; x.deck.start(x.cueFrom, x.cueSpan, wavGain(x), x.cueSeed);
            }
            x.deck.bend *= std::exp(-float(B) / SR / (0.01f * std::pow(100.f, a.decay)));
            a.note = x.note + p[TR_TUNE] + mod[3] + p[TR_FM_AMT] * x.deck.bend * 24;
            spin(*x.wave, x.deck, pace(x, p), a.note - TR_WAV_ROOT, p[TR_HOLD] > 0.5f, level > 0.5f, a.timbre, a.decay, x.aux > 1e-4f || p[TR_AUX] > 0, p[TR_AUX] > 0.5f, {grain(p), a.morph, a.harmonics, p[TR_AUX]}, wo, wa);
            const Head &h = x.deck.h[0]; double L = h.len;
            for (int i = 0; i < TR_SPECKS; i++) { const Speck &s = h.s[i]; sSpeck[k][i].store(h.on && h.mode == 2 && s.len > 0 ? float(s.at / x.wave->n) : -1, std::memory_order_relaxed); }
            if (h.mode == 2 && grain(p) == 2) sHead[k].store(h.on ? a.morph * 0.999f : -1, std::memory_order_relaxed);
            else sHead[k].store(h.on ? float((h.from + (p[TR_AUX] > 0.5f ? std::max(0.0, L - h.rel) : h.rel)) / x.wave->n) : -1, std::memory_order_relaxed);
        }
    } else { if (!x.deck.quiet()) { x.deck.clear(); for (Extra &c : x.more) c.deck.clear(); } sHead[k].store(-1, std::memory_order_relaxed); x.voice.Render(a, m, f, B); }
    float yo[plaits::kMaxBlockSize], ya[plaits::kMaxBlockSize], n0 = x.norm;
    bool many = chord(k, x, p, a, m, enveloped(engine), yo, ya);

    // LE FONDU. Le mélange des deux se fait avant la casse et le filtre, qui leur sont communs ; aux deux bouts, chacun y entre comme s'il était seul.
    float trim = std::max(0.f, std::min(8.f, p[TR_TRIM])), goal = x.twinned() ? unit(p[TR_BLEND]) : 0, y2[plaits::kMaxBlockSize], a0 = x.mixA, b0 = x.mixB;
    bool two = x.twinned() && (goal > 0 || x.blend > 0 || ((moves[pattern][k] | aims[k] | touched[k]) >> TR_BLEND & 1)), mixed = two || a0 != 1;
    if (two) {
        float g2 = 1, chip = engine == 7 ? x.chip : 1;
        twin(k, p, mod, cue, trig, level, y2, g2);
        x.blend += (goal - x.blend) * 0.06f; if (std::fabs(goal - x.blend) < 1e-4f) x.blend = goal;
        float one = std::max(1e-4f, gain / std::max(1e-6f, chip)), t2 = std::max(0.01f, std::min(8.f, x.twin[TR_TRIM])), t1 = std::max(0.01f, trim), b = x.blend;
        g2 = std::max(1e-4f, g2);
        if (b > 0) { gain = std::pow(one, 1 - b) * std::pow(g2, b); trim = std::pow(t1, 1 - b) * std::pow(t2, b); }
        x.mixA = b > 0 ? std::cos(b * float(M_PI) / 2) * (one / gain) * (t1 / trim) * chip : 1; x.mixB = b > 0 ? std::sin(b * float(M_PI) / 2) * (g2 / gain) * (t2 / trim) : 0;
        if (b >= 1) x.mixA = 0;
    } else { x.blend = x.mixB = 0; x.mixA = 1; }

    bool stammers = x.loop || x.turn >= 0;
    float voiced = gain;
    if (stammers) {                     // le morceau répété garde la force de la note qui l'a fait
        const int G = kGrab / 8 - 1;
        grabGain[k][(clock / B) & G] = gain;
        if (x.loop && x.turn != clock) gain = grabGain[k][((x.from + int(std::fmod(double(clock - x.anchor), x.size))) / B) & G];
        else if (x.turn == clock && x.chop && !x.fresh) gain = grabGain[k][(x.from / B) & G];
    }
    x.crush += (unit(p[TR_CRUSH] + mod[7]) - x.crush) * 0.1f;
    bool crushes = x.crush > 0.003f; float keep = 1, levels = 1, blend = std::min(1.f, x.crush * 20), loud = 1.5f * std::max(0.05f, x.trim);
    if (crushes) tr_crush(x.crush, &keep, &levels);

    float lv = p[TR_LEVEL], wantGain = quiet(k) ? 0 : lv * lv * 1.6f * gain;
    wantGain *= swell;
    float pan = std::max(-1.f, std::min(1.f, p[TR_PAN] + mod[6]));
    float wl = std::cos((pan + 1) * float(M_PI) / 4), wr = std::sin((pan + 1) * float(M_PI) / 4);
    x.cut += (std::max(-1.f, std::min(1.f, p[TR_FILTER] + mod[4])) - x.cut) * 0.05f;
    x.lp.set(21000.f * std::pow(2.f, std::min(0.f, x.cut + 0.02f) * 9));
    x.hp.set(18.f * std::pow(2.f, std::max(0.f, x.cut - 0.02f) * 9));
    float dg0 = x.gain, s0 = x.sendD, s1 = x.sendR, l0 = x.panL, r0 = x.panR;
    // un gain qui monte pour une attaque doit être là à l'attaque ; un gain qui tombe se fait en douceur
    x.gain += (wantGain - x.gain) * 0.2f; x.panL += (wl - x.panL) * 0.1f; x.panR += (wr - x.panR) * 0.1f;
    x.sendD += (p[TR_DELAY] * p[TR_DELAY] - x.sendD) * 0.1f; x.sendR += (p[TR_REVERB] * p[TR_REVERB] - x.sendR) * 0.1f;
    x.drive += (p[TR_DRIVE] - x.drive) * 0.1f; x.aux += (p[TR_AUX] - x.aux) * 0.1f;
    x.trim += (trim - x.trim) * 0.2f;
    float pre = 1 + 11 * x.drive * x.drive, post = 1 / (1 + 2.6f * x.drive), peak = 0;
    float dk = k == 0 ? 1 : duck;
    float toss = k < TR_TRACKS && engine != 21 ? 1.8f * thrown : 0;
    uint32_t sc = scopeAt.load(std::memory_order_relaxed);
    for (int i = 0; i < B; i++) {
        float z = float(i + 1) / B, y = wav ? wo[i] + (wa[i] - wo[i]) * x.aux : (f[i].out + (f[i].aux - f[i].out) * x.aux) / 32768.f;
        if (many) y = (y + (yo[i] + (ya[i] - yo[i]) * x.aux) / 32768.f) * (n0 + (x.norm - n0) * z);
        if (mixed) y = y * (a0 + (x.mixA - a0) * z) + (two ? y2[i] * (b0 + (x.mixB - b0) * z) : 0);
        if (stammers) y = caught(x, k, i, y, voiced);
        if (crushes) {                  // des paliers serrés près de zéro, comme les vieux échantillonneurs : ce qui est faible garde son grain
            x.grain += keep;
            if (x.grain >= 1) { x.grain -= 1; float u = y * loud, c = std::round(std::log1p(40 * std::fabs(u)) / 3.7136f * levels) / levels; x.stuck = std::copysign(std::expm1(c * 3.7136f) / 40, u) / loud; }
            y += (x.stuck - y) * blend;
        }
        if (x.drive > 0.005f) { float h = std::tanh(y * pre) * post; y += (h - y) * std::min(1.f, x.drive * 8); }
        float lo, hi, u;
        x.lp.run(y, lo, u); x.hp.run(lo, u, hi);
        y = hi * (dg0 + (x.gain - dg0) * z) * x.trim;
        peak = std::max(peak, std::fabs(y));
        if (!(i & 1)) scope[k][(sc + i / 2) % TR_SCOPE].store(y, std::memory_order_relaxed);
        y *= dk;
        float yl = y * (l0 + (x.panL - l0) * z) * 1.2f, yr = y * (r0 + (x.panR - r0) * z) * 1.2f;
        l[i] += yl; r[i] += yr;
        stem[k][0][i] = yl; stem[k][1][i] = yr;
        float a1 = s0 + (x.sendD - s0) * z + toss, a2 = s1 + (x.sendR - s1) * z;
        dl[2 * i] += yl * a1; dl[2 * i + 1] += yr * a1;
        rv[2 * i] += yl * a2; rv[2 * i + 1] += yr * a2;
    }
    if (peak > peaks[k].load(std::memory_order_relaxed)) peaks[k].store(peak, std::memory_order_relaxed);
}

void Engine::block() {
    drain();
    sequence();
    drift();
    float dl[2 * plaits::kMaxBlockSize] = {}, rv[2 * plaits::kMaxBlockSize] = {}, wl[plaits::kMaxBlockSize], wr[plaits::kMaxBlockSize];
    std::fill(outL, outL + B, 0.f); std::fill(outR, outR + B, 0.f);
    // la pompe : la piste 1 creuse les autres
    duckEnv *= std::exp(-float(B) / SR / (0.35f * 60 / tempo()));
    float want = 1 - whole(TR_PUMP) * std::min(1.f, duckEnv * 1.25f);
    duck += (want - duck) * (want < duck ? 0.12f : 0.4f);
    for (int k = 0; k < TR_TRACKS; k++) voice(k, outL, outR, dl, rv);
    scopeAt.fetch_add(B / 2, std::memory_order_release);

    // l'écho : croisé, réglé sur le tempo ; changer sa durée tord la bande
    const int M = (1 << 18) - 1;
    int di = std::max(0, std::min(TR_DLY_TIMES - 1, int(g[TR_DLY_TIME] + 0.5f)));
    float goal = std::min(260000.f, tr_dly_steps[di] * SR * 15 / tempo()), feed = whole(TR_DLY_FEED) * 1.02f;
    thrown += ((held(TR_THROW) ? 1.f : 0.f) - thrown) * 0.05f; feed += thrown * std::max(0.f, 0.8f - feed);
    for (int i = 0; i < B; i++) {
        dtime += (goal - dtime) * 0.00015f;
        int n = int(dtime); float fr = dtime - n, o[2];
        for (int c = 0; c < 2; c++) {
            float a = dly[c][(dw - n) & M], b = dly[c][(dw - n - 1) & M], y = a + (b - a) * fr;
            dlp[c] += (y - dlp[c]) * 0.42f; dhp[c] += (dlp[c] - dhp[c]) * 0.016f;
            o[c] = dlp[c] - dhp[c];
        }
        dly[0][dw] = std::tanh(0.7f * (dl[2 * i] + dl[2 * i + 1]) + o[1] * feed);
        dly[1][dw] = std::tanh(o[0]);
        dw = (dw + 1) & M;
        outL[i] += o[0] * duck; outR[i] += o[1] * duck;
        stem[TR_TRACKS][0][i] = o[0] * duck; stem[TR_TRACKS][1][i] = o[1] * duck;
        wl[i] = rv[2 * i] + o[0] * 0.12f; wr[i] = rv[2 * i + 1] + o[1] * 0.12f;
    }
    float room01 = whole(TR_ROOM);
    reverb.set_time(0.35f + 0.62f * room01);
    reverb.set_lp(0.85f - 0.35f * room01);
    reverb.Process(wl, wr, B);

    float v0 = vol, ps[2] = {0, 0};
    vol += (g[TR_VOLUME] * g[TR_VOLUME] - vol) * 0.1f; satur += (whole(TR_SATUR) - satur) * 0.1f;
    float pre = 1 + 5 * satur * satur, post = 1 / (1 + 1.6f * satur);
    for (int i = 0; i < B; i++) { stem[TR_TRACKS][0][i] += wl[i] * 1.6f * duck; stem[TR_TRACKS][1][i] += wr[i] * 1.6f * duck; }
    if (roll || tape || sweep > 0 || held(TR_SWEEP) || openFor > 0) {
        holds();
        for (int i = 0; i < B; i++) { outL[i] = outR[i] = 0; for (auto &s : stem) { outL[i] += s[0][i]; outR[i] += s[1][i]; } }
    } else for (int i = 0; i < B; i++) { outL[i] += wl[i] * 1.6f * duck; outR[i] += wr[i] * 1.6f * duck; }
    for (int i = 0; i < B; i++) {
        float y[2] = {outL[i] * 1.7f, outR[i] * 1.7f};
        for (float &s : y) if (satur > 0.005f) { float h = std::tanh(s * pre) * post; s += (h - s) * std::min(1.f, satur * 8); }
        // le limiteur : attaque immédiate, jamais au-dessus de 0,95
        float top = std::max(std::fabs(y[0]), std::fabs(y[1]));
        limit = top > limit ? top : limit + (top - limit) * 0.00025f;
        float vl = v0 + (vol - v0) * (i + 1) / B, gn = (limit > 0.95f ? 0.95f / limit : 1) * vl;
        // les pistes séparées : mêmes niveaux, sans la chauffe ni le limiteur ; leur somme est le mélange d'avant ces deux-là
        for (auto &s : stem) { s[0][i] *= 1.7f * vl; s[1][i] *= 1.7f * vl; }
        outL[i] = y[0] * gn; outR[i] = y[1] * gn;
        ps[0] = std::max(ps[0], std::fabs(outL[i])); ps[1] = std::max(ps[1], std::fabs(outR[i]));
    }
    for (int c = 0; c < 2; c++) if (ps[c] > peaks[8 + c].load(std::memory_order_relaxed)) peaks[8 + c].store(ps[c], std::memory_order_relaxed);
    for (int i = 0; i < B && takePhase == 2; i++) {
        int64_t at = clock + i;
        if (takeTo >= 0 && at >= takeTo) { takePhase = 0; break; }
        if (at < takeFrom) continue;
        bool ok = take.push(outL[i]) && take.push(outR[i]);
        if (takeStems) for (auto &s : stem) ok = ok && stems.push(s[0][i]) && stems.push(s[1][i]);
        if (!ok) { lost = true; takePhase = 0; }
    }
    clock += B;
    sTakeBars = takeBars; sTakeCut = takeCut;
    if (takePhase == 2) sTakeAt = std::max(0.0, pos - takePos) / 16;
    // en dernier, et seulement si ça change : 0 veut dire que tout est dans la file
    if (takePhase != takeShown) sTake = takeShown = takePhase;

    sSong = playing && sings() && songIn ? songAt : -1; sTurn = songTurn; sPassage = passage; sSongNext = playing ? songNext : -1; sSongFrom = songFrom;
    sPlaying = playing; sRec = rec; sPattern = pattern; sQueued = queued; sPos = playing ? std::max(0.0, pos - double(start)) : 0; sDuck = duck;
    sTempo = tempo(); sSync = link ? 3 : !f.on ? 0 : f.alive ? 2 : 1;
}

}  // namespace

extern "C" {

void tr_boot(void) {
    { Cmd c; while (uiQ.pop(c)) toss(c.wave); Wave *w; while (spent.pop(w)) toss(w); } for (auto &h : sHead) h = -1; for (auto &t : sSpeck) for (auto &s : t) s = -1;
    uiQ.clear(); midiQ.clear(); midiOut.clear(); sTempo = 120; sSync = 0; written.clear(); played.clear(); e.planOn = false; sPlanned = 0; take.clear(); stems.clear();
    lost = false; sTake = 0; sTakeBars = 0; sTakeCut = false; sTakeAt = 0; scopeAt = 0;
    for (auto &p : peaks) p = 0;
    for (auto &s : scope) for (auto &v : s) v = 0;
    for (int k = 0; k < TR_TRACKS; k++) { hits[k] = 0; sStep[k] = 0; sArp[k] = sNote[k] = sHeard[k] = -1; sForm[k] = 0; }
    sSong = sSongNext = -1; sTurn = sSongFrom = 0;
    sPlaying = sRec = false; sPattern = 0; sQueued = -1; sPos = 0; sDuck = 1;
    e.boot();
}

// Les queues d'écho et de réverbe finissent en nombres dénormalisés, qu'un processeur Intel
// calcule jusqu'à cent fois plus lentement : on les ramène à zéro le temps du rendu, puis on
// rend au fil d'exécution le réglage qu'il avait.
struct FlushDenormals {
#if defined(__x86_64__)
    unsigned int was = _mm_getcsr();
    FlushDenormals() { _mm_setcsr(was | 0x8040); }  // FTZ (bit 15) et DAZ (bit 6)
    ~FlushDenormals() { _mm_setcsr(was); }
#elif defined(__aarch64__)
    uint64_t was;
    FlushDenormals() { __asm__ volatile("mrs %0, fpcr" : "=r"(was)); __asm__ volatile("msr fpcr, %0" :: "r"(was | (1ull << 24))); }
    ~FlushDenormals() { __asm__ volatile("msr fpcr, %0" :: "r"(was)); }
#endif
};

void tr_render(float *l, float *r, uint32_t frames) { tr_render_at(l, r, frames, e.hostNext, 1); }
void tr_render_at(float *l, float *r, uint32_t frames, double host, double perFrame) {
    FlushDenormals flush;
    // l'heure donnée par la carte tremble un peu : on la lisse, sauf si elle saute
    double off = host - e.hostNext, at = perFrame == e.perFrame && std::fabs(off) < 0.005 * SR * perFrame ? e.hostNext + off * 0.05 : host;
    e.perFrame = perFrame; e.hostNext = at + frames * perFrame; e.host = at;
    if (e.link) lk_capture();
    for (uint32_t i = 0; i < frames;) {
        if (e.left == 0) { e.host = at + i * perFrame; e.block(); e.left = B; }
        uint32_t n = std::min(uint32_t(e.left), frames - i);
        std::copy_n(e.outL + B - e.left, n, l + i);
        if (r) std::copy_n(e.outR + B - e.left, n, r + i);
        e.left -= int(n); i += n;
    }
}

static bool ui(Kind k, int a, int b, int c, float f = 0) { return uiQ.push({k, int16_t(a), int16_t(b), int16_t(c), f, {}}); }
static bool in(int v, int n) { return v >= 0 && v < n; }
bool tr_set(int t, int p, float v) { return in(t, TR_TRACKS) && in(p, TR_PARAMS) && std::isfinite(v) && ui(SET, t, p, 0, p == TR_ENGINE ? std::max(0.f, std::min(float(TR_WAV), v)) : v); }
static bool wav(int t, int which, const float *d, uint32_t n) {
    Wave *w; while (spent.pop(w)) toss(w);
    if (!in(t, TR_TRACKS) || n > TR_WAV_MAX) return false;
    w = nullptr;
    if (d && n) { w = new Wave{n, new float[n]}; for (uint32_t i = 0; i < n; i++) w->d[i] = std::isfinite(d[i]) ? std::max(-4.f, std::min(4.f, d[i])) : 0; listen(*w); }
    if (uiQ.push({WAV, int16_t(t), int16_t(which), 0, 0, {}, 0, w})) return true;
    toss(w); return false;
}
bool tr_wav(int t, const float *d, uint32_t n) { return wav(t, 0, d, n); }
bool tr_twin_wav(int t, const float *d, uint32_t n) { return wav(t, 1, d, n); }
bool tr_twin(int t, int p, float v) { return in(t, TR_TRACKS) && in(p, TR_PARAMS) && (unsigned long long)(TR_VOICED) >> p & 1 && std::isfinite(v) && ui(TWIN, t, p, 0, p == TR_ENGINE ? std::max(-1.f, std::min(float(TR_WAV), v)) : v); }
void tr_wav_specks(int t, float *out) { for (int i = 0; i < TR_SPECKS; i++) out[i] = in(t, TR_TRACKS) ? sSpeck[t][i].load(std::memory_order_relaxed) : -1; }
tr_clock tr_clock_now(void) {
    for (;;) {
        uint32_t n = sClockTurn.load(std::memory_order_acquire); if (n & 1) continue;
        tr_clock c = {sClockOn.load(std::memory_order_relaxed), sClock[0].load(std::memory_order_relaxed), sClock[1].load(std::memory_order_relaxed), sClock[2].load(std::memory_order_relaxed), sClock[3].load(std::memory_order_relaxed)};
        std::atomic_thread_fence(std::memory_order_acquire);
        if (sClockTurn.load(std::memory_order_relaxed) == n) return c;
    }
}
// l'entrée : les échantillons dans un anneau, et l'heure de chaque bloc dans un autre
struct InBlock { double host; uint32_t n; };
static const uint32_t kIn = 1 << 21; static float inRing[kIn]; static std::atomic<uint64_t> inW{0}, inR{0}; static Ring<InBlock, 4096> inQ;
bool tr_in_push(const float *d, uint32_t n, double host) {
    uint64_t w = inW.load(std::memory_order_relaxed);
    if (w + n - inR.load(std::memory_order_acquire) > kIn) return false;
    for (uint32_t i = 0; i < n; i++) inRing[(w + i) & (kIn - 1)] = d[i];
    if (!inQ.push({host, n})) return false;
    inW.store(w + n, std::memory_order_release); return true;
}
uint32_t tr_in_pull(float *out, uint32_t most, double *host) {
    static InBlock b; static uint32_t done = 0; uint64_t r = inR.load(std::memory_order_relaxed);
    if (done >= b.n) { if (!inQ.pop(b)) { b.n = done = 0; return 0; } done = 0; }
    while (inW.load(std::memory_order_acquire) < r + (b.n - done)) {}      // le bloc est annoncé un instant avant d'être compté
    uint32_t n = std::min(most, b.n - done); for (uint32_t i = 0; i < n; i++) out[i] = inRing[(r + i) & (kIn - 1)];
    *host = b.host; if (done) *host = -1; done += n; inR.store(r + n, std::memory_order_release); return n;
}
void tr_in_clear(void) { float x[256]; double h; while (tr_in_pull(x, 256, &h)) {} }
float tr_wav_head(int t) { return in(t, TR_TRACKS) ? sHead[t].load(std::memory_order_relaxed) : -1; }
bool tr_set_global(int p, float v) { return in(p, TR_GLOBALS) && std::isfinite(v) && ui(GLOBAL, 0, p, 0, p == TR_TEMPO ? std::max(30.f, std::min(300.f, v)) : v); }
bool tr_set_step(int p, int t, int s, tr_step v) {
    if (!in(p, TR_PATTERNS) || !in(t, TR_TRACKS) || !in(s, TR_STEPS)) return false;
    return uiQ.push({STEP, int16_t(p), int16_t(t), int16_t(s), 0, v});
}
static bool moving(int p) { return in(p, TR_PARAMS) && (unsigned long long)(TR_MOVING) >> p & 1; }
bool tr_motion(int q, int t, int p, int i, float v) { return in(q, TR_PATTERNS) && in(t, TR_TRACKS) && moving(p) && in(i, TR_STEPS) && std::isfinite(v) && ui(MOTION, q << 3 | t, p, i, v); }
bool tr_motion_length(int q, int t, int p, int n) { return in(q, TR_PATTERNS) && in(t, TR_TRACKS) && moving(p) && n >= 1 && n <= TR_STEPS && ui(MOTION_LENGTH, q << 3 | t, p, n); }
bool tr_touch(int t, int p, bool on) { return in(t, TR_TRACKS) && moving(p) && ui(TOUCH, t, p, on); }
bool tr_macro_aim(int t, int p, float v) { return (t == TR_TRACKS ? in(p, TR_GLOBALS) && TR_AIMING >> p & 1 : in(t, TR_TRACKS) && moving(p)) && std::isfinite(v) && ui(AIM, t, p, 0, v); }
bool tr_macro_ride(int q, int i, float v) { return in(q, TR_PATTERNS) && in(i, TR_STEPS) && std::isfinite(v) && ui(RIDE, q, 0, i, v); }
bool tr_macro_length(int q, int n) { return in(q, TR_PATTERNS) && n >= 1 && n <= TR_STEPS && ui(RIDE_LENGTH, q, 0, n); }
bool tr_macro_touch(bool on) { return ui(RIDE_TOUCH, 0, 0, on); }
bool tr_set_length(int p, int t, int n) { return in(p, TR_PATTERNS) && in(t, TR_TRACKS) && n >= 1 && n <= TR_STEPS && ui(LENGTH, p, t, n); }
bool tr_play(bool on) { return ui(PLAY, on, 0, 0); }
bool tr_rec(bool on) { return ui(REC, on, 0, 0); }
bool tr_pattern(int p, int last) { return in(p, TR_PATTERNS) && in(last, TR_PATTERNS) && ui(PATTERN, p, std::max(p, last), 0); }
bool tr_plan(int w, int m, int p, int id) { return in(w, 256) && in(m, 256) && p >= -1 && p < TR_PATTERNS && in(id, 32768) && ui(PLAN, int16_t(uint16_t(m << 8 | w)), p, id); }
bool tr_song_part(int i, int p, int n, int m, int x) { return in(x, TR_EXITS) && in(i, TR_SONG) && in(p, TR_PATTERNS) && n >= 1 && n <= 64 && in(m, 256) && ui(SONG_PART, i, p, int16_t(uint16_t(m << 8 | n)), float(x)); }
bool tr_song_span(int i, int bars, int from) { return in(i, TR_SONG) && in(bars, 1000) && in(from, 1000) && ui(SONG_SPAN, i, bars, from); }
bool tr_song(int n, bool on, bool loop) { return n >= 0 && n <= TR_SONG && ui(SONG_SET, n, on, loop); }
bool tr_song_go(int i) { return in(i, TR_SONG) && ui(SONG_GO, i, 0, 0); }
bool tr_song_moved(int a, int f) { return in(a, TR_SONG) && in(f, TR_SONG) && ui(SONG_MOVED, a, f, 0); }
bool tr_scale(int p, int f) { return in(p, 4096) && in(f, 256) && ui(SCALE, p, f, 0); }
bool tr_hand(int t, int chord, int strum) { return in(t, TR_TRACKS) && ui(HAND, t, std::max(0, std::min(255, chord)), std::max(0, std::min(101, strum))); }
bool tr_chord_scale(int p, int r) { return in(p, 4096) && in(r, 12) && ui(CHORDAL, p & 4095 ? p : 4095, r, 0); }
int tr_chord(int kind, int voicing, int p, int root, int note, int *out) {
    // la place de chaque note : en degrés pour les gammes de sept ou huit notes, sinon l'intervalle visé ; 12 : l'octave, exacte
    static const int degrees[TR_CHORDS][TR_VOICES] = {{}, {2, 4}, {2, 4, 6}, {2, 6, 8}, {2, 4, 5}, {1, 4}, {3, 4}, {4, -12}, {-12, -24}, {3, 6}, {1, 2}};
    static const float wanted[] = {0, 2, 3.5f, 5, 7, 9, 10.5f, 12, 14};
    out[0] = note;
    if (kind <= 0 || kind >= TR_CHORDS || !(p & 4095)) return 1;
    int n = 1, size = 0; for (int i = 0; i < 12; i++) size += p >> i & 1;
    auto has = [&](int m) { return p >> ((m % 12) + 12) % 12 & 1; };
    auto used = [&](int m) { for (int i = 0; i < n; i++) if ((out[i] - m) % 12 == 0) return true; return false; };
    for (int i = 0; i < TR_VOICES - 1 && degrees[kind][i]; i++) {
        int d = degrees[kind][i], m = note;
        if (d < 0) { out[n++] = note - d; continue; }
        if (size == 7 || size == 8) {
            d += d >= 7 ? size - 7 : 0;
            while (d) if (has(++m)) d--;
            if (used(m)) continue;
        } else {
            float best = 99; int at = -1;
            for (int q = note + 1; q < note + 24; q++) if (has(q) && !used(q) && std::fabs(q - note - wanted[d]) < best) { best = std::fabs(q - note - wanted[d]); at = q; }
            if (at < 0) continue;
            m = at;
        }
        out[n++] = m;
    }
    int low = note - (((note - root) % 12) + 12) % 12;       // la tonique juste en dessous
    for (int i = 1; i < n; i++) {
        int &m = out[i];
        if ((m - note) % 12 == 0) continue;
        if (voicing == 1 || (voicing == 2 && i >= 2)) m -= 12;
        else if (voicing == 3 && i == 1) m += 12;
        else if (voicing == 4) { while (m >= low + 12) m -= 12; while (m < low) m += 12; }
    }
    for (int i = 1; i < n; i++) { while (out[i] > 127) out[i] -= 12; while (out[i] < 0) out[i] += 12; }
    std::sort(out + 1, out + n);
    n = int(std::unique(out + 1, out + n) - out);           // au bout du clavier, deux notes ramenées d'une octave peuvent se rejoindre
    return int(std::remove(out + 1, out + n, note) - out);
}
void tr_crush(float a, float *keep, float *levels) { *keep = std::pow(2.f, -5 * a); *levels = std::pow(2.f, 9.5f - 7.5f * a); }
int tr_snap(int p, int n) {
    if (!(p & 4095)) return n;
    for (int d = 0; d < 12; d++) for (int m : {n - d, n + d}) if (m >= 0 && m < 128 && p >> m % 12 & 1) return m;
    return n;
}
bool tr_note(int t, int n, int v) { return in(t, TR_TRACKS) && in(n, 128) && in(v, 128) && ui(NOTE, t, n, v); }
bool tr_taste(int t, int n, int v) { return in(t, TR_TRACKS) && in(n, 128) && in(v, 128) && ui(TASTE, t, n, v); }
bool tr_arp(int t, int p, float v) { return in(t, TR_TRACKS) && in(p, TR_ARP_PARAMS) && std::isfinite(v) && ui(ARP, t, p, 0, v); }
bool tr_arp_step(int t, int i, tr_step s) { return in(t, TR_TRACKS) && in(i, TR_ARP_STEPMAX) && uiQ.push({ARPSTEP, int16_t(t), int16_t(i), 0, 0, s}); }
bool tr_midi_note(int t, int n, int v) { return in(t, TR_TRACKS) && in(n, 128) && in(v, 128) && midiQ.push({NOTE, int16_t(t), int16_t(n), int16_t(v), 0, {}}); }
bool tr_hold(int w, bool on) { return in(w, TR_HOLDS) && ui(HOLD, w, on, 0); }
bool tr_midi_mode(bool notes, bool clock, bool follow) { return ui(MIDI_MODE, notes, clock, follow); }
bool tr_midi_realtime(int status, int value, double host) { return midiQ.push({REALTIME, int16_t(status), int16_t(value), 0, 0, {}, host}); }
bool tr_link(bool on, bool startStop, float tempo) {
    if (on) { lk_enable(true, tempo); lk_start_stop(startStop); return ui(LINK, 1, 0, 0); }
    bool ok = ui(LINK, 0, 0, 0); lk_enable(false, tempo); return ok;
}
int tr_link_peers(void) { return lk_peers(); }
bool tr_midi_next(tr_midi *m) { return midiOut.pop(*m); }
bool tr_take_written(tr_written *w) { return written.pop(*w); }
bool tr_take_played(tr_played *p) { return played.pop(*p); }

tr_state_t tr_state(void) {
    tr_state_t s; s.planned = sPlanned;
    s.song = sSong; s.turn = sTurn; s.passage = sPassage; s.songNext = sSongNext; s.songFrom = sSongFrom;
    s.playing = sPlaying; s.rec = sRec; s.pattern = sPattern; s.queued = sQueued; s.pos = sPos; s.duck = sDuck; s.tempo = sTempo; s.sync = sSync;
    for (int k = 0; k < TR_TRACKS; k++) { s.step[k] = sStep[k]; s.hits[k] = hits[k]; s.arp[k] = sArp[k]; s.note[k] = sNote[k]; s.heard[k] = sHeard[k]; s.form[k] = sForm[k]; for (int i = 0; i < 2; i++) s.lfo[2 * k + i] = lfoAt[k][i].load(std::memory_order_relaxed); }
    return s;
}
void tr_peaks(float *o) { for (int i = 0; i < 10; i++) o[i] = peaks[i].exchange(0); }
void tr_scope(int t, float *o, int n) {
    uint32_t at = scopeAt.load(std::memory_order_acquire);
    for (int i = 0; i < n; i++) o[i] = scope[t][(at - uint32_t(n) + uint32_t(i)) % TR_SCOPE].load(std::memory_order_relaxed);
}

bool tr_take(int bars, bool halt, bool split) {
    if (bars < 0 || bars > 999 || sTake != 0) return false;
    float x; while (take.pop(x)) {}
    while (stems.pop(x)) {}
    lost = false; sTakeAt = 0; sTake = 1;
    if (ui(TAKE, bars, halt, split)) return true;
    sTake = 0;
    return false;
}
bool tr_take_end(bool now) { return ui(TAKE_END, now, 0, 0); }
tr_take_info tr_take_state(void) { tr_take_info i; i.phase = sTake; i.bars = sTakeBars; i.at = sTakeAt; i.cut = sTakeCut; return i; }
uint32_t tr_record_read(float *o, uint32_t frames) {
    uint32_t have = (take.w.load(std::memory_order_acquire) - take.r.load(std::memory_order_relaxed)) / 2, n = std::min(have, frames);
    for (uint32_t i = 0; i < 2 * n; i++) take.pop(o[i]);
    return n;
}
uint32_t tr_stems_read(float *o, uint32_t frames) {
    const uint32_t c = 2 * TR_STEMS;
    uint32_t have = (stems.w.load(std::memory_order_acquire) - stems.r.load(std::memory_order_relaxed)) / c, n = std::min(have, frames);
    for (uint32_t i = 0; i < c * n; i++) stems.pop(o[i]);
    return n;
}
bool tr_record_lost(void) { return lost; }

}
