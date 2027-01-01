// L'ordre dans lequel un accord s'égrène : ArpEngine, d'Arpège (github.com/obareau/arpege, MIT), récrit sans allocation pour le fil audio.
#pragma once
#include <algorithm>
#include <cstdint>

struct ArpOrder {
    enum { UP, DOWN, UP_DOWN, UP_DOWN_INC, DOWN_UP, DOWN_UP_INC, PLAYED, CONVERGE, DIVERGE, CONV_DIV, THUMB_UP, THUMB_UP_DOWN, PINKY_UP, PINKY_UP_DOWN,
           RANDOM, RANDOM_NO_REPEAT, RANDOM_ONCE, RANDOM_WALK, STAIRS, SKIP, OCTAVE_JUMP, INVERSIONS, COUNT };
    enum { kNotes = 96, kSeq = 400 };

    int order = UP, octaves = 1;
    int played[kNotes], np = 0;             // dans l'ordre d'arrivée, sans doublon
    int e[kNotes * 4], m = 0;               // triées, étendues aux octaves
    int seq[kSeq], n = 0;
    int i = 0, cycle = 0, walk = 0, last = -1;
    int bag[kNotes * 4], nb = 0, once[kNotes * 4], no = 0;

    void clear() { np = m = n = nb = no = 0; restart(); }
    void restart() { i = cycle = walk = nb = 0; last = -1; }
    void add(int note) { if (note >= 0 && note < 128 && np < kNotes && std::find(played, played + np, note) == played + np) played[np++] = note; }

    template <typename R> void build(R &&rnd) {
        int base[kNotes]; std::copy(played, played + np, base); std::sort(base, base + np);
        m = n = 0;
        if (!np) return;
        for (int o = 0; o < octaves; o++) for (int k = 0; k < np; k++) if (base[k] + 12 * o < 128) e[m++] = base[k] + 12 * o;
        auto put = [&](int k) { if (n < kSeq) seq[n++] = e[k]; };
        auto up = [&](int a, int b) { for (int k = a; k < b; k++) put(k); };
        auto down = [&](int a, int b) { for (int k = b - 1; k >= a; k--) put(k); };
        auto conv = [&] { for (int l = 0, r = m - 1; l <= r; l++, r--) { put(l); if (l != r) put(r); } };
        auto flip = [&](int from, int skip) { int to = n; for (int k = to - 1 - skip; k >= from && n < kSeq; k--) seq[n++] = seq[k]; };
        switch (order) {
        case DOWN: down(0, m); break;
        case UP_DOWN: up(0, m); if (m > 2) down(1, m - 1); break;
        case UP_DOWN_INC: up(0, m); down(0, m); break;
        case DOWN_UP: down(0, m); if (m > 2) up(1, m - 1); break;
        case DOWN_UP_INC: down(0, m); up(0, m); break;
        case PLAYED: for (int o = 0; o < octaves; o++) for (int k = 0; k < np; k++) if (played[k] + 12 * o < 128 && n < kSeq) seq[n++] = played[k] + 12 * o; break;
        case CONVERGE: conv(); break;
        case DIVERGE: conv(); std::reverse(seq, seq + n); break;
        case CONV_DIV: conv(); flip(0, 1); break;
        case THUMB_UP: case THUMB_UP_DOWN:
            if (m == 1) put(0);
            for (int k = 1; k < m; k++) { put(0); put(k); }
            if (order == THUMB_UP_DOWN && m > 3) for (int k = m - 2; k >= 2; k--) { put(0); put(k); }
            break;
        case PINKY_UP: case PINKY_UP_DOWN:
            if (m == 1) put(0);
            for (int k = 0; k < m - 1; k++) { put(k); put(m - 1); }
            if (order == PINKY_UP_DOWN && m > 2) for (int k = m - 3; k >= 1; k--) { put(k); put(m - 1); }
            break;
        case STAIRS: if (m < 3) up(0, m); else for (int k = 0; k + 2 < m; k++) up(k, k + 3); break;
        case SKIP: for (int k = 0; k < m; k += 2) put(k); for (int k = 1; k < m; k += 2) put(k); break;
        case OCTAVE_JUMP: for (int k = 0; k < m; k++) { put(k); if (e[k] + 12 < 128 && n < kSeq) seq[n++] = e[k] + 12; } break;
        case INVERSIONS: invert(base); break;
        case RANDOM_ONCE:
            if (no != m) { no = m; shuffle(once, m, rnd); }
            for (int k = 0; k < m; k++) put(once[k]);
            break;
        default: up(0, m);
        }
        i = n ? i % n : 0;
        walk = std::min(walk, std::max(0, m - 1));
        nb = int(std::remove_if(bag, bag + nb, [&](int k) { return k >= m; }) - bag);
    }
    void invert(const int *base) {
        int k = cycle % np; n = 0;
        for (int o = 0; o < octaves; o++) for (int j = 0; j < np; j++) {
            int v = base[(j + k) % np] + (j + k >= np ? 12 : 0) + 12 * o;
            if (v < 128 && n < kSeq) seq[n++] = v;
        }
    }
    template <typename R> static void shuffle(int *a, int m, R &&rnd) {
        for (int k = 0; k < m; k++) a[k] = k;
        for (int k = m - 1; k > 0; k--) std::swap(a[k], a[std::min(k, int(rnd() * (k + 1)))]);
    }
    /// La note suivante, ou -1.
    template <typename R> int next(R &&rnd) {
        if (!m || !n) return -1;
        switch (order) {
        case RANDOM: return last = e[std::min(m - 1, int(rnd() * m))];
        case RANDOM_NO_REPEAT:
            if (!nb) {
                shuffle(bag, m, rnd); nb = m;
                if (m > 1 && e[bag[nb - 1]] == last) std::swap(bag[0], bag[nb - 1]);    // pas deux fois la même à la jointure de deux tirages
            }
            return last = e[bag[--nb]];
        case RANDOM_WALK:
            if (m > 1) { walk += rnd() < 0.5f ? 1 : -1; if (walk < 0) walk = 1; else if (walk >= m) walk = m - 2; }
            return last = e[walk];
        }
        if (i >= n) i = 0;
        int v = seq[i++];
        if (i >= n) {
            i = 0;
            if (order == INVERSIONS) { cycle++; int base[kNotes]; std::copy(played, played + np, base); std::sort(base, base + np); invert(base); }
        }
        return last = v;
    }
};
