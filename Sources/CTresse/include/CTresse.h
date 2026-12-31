// Tresse — le moteur : huit voix Plaits, séquenceur, effets. Tout tourne dans le fil audio, à 48 kHz.
#pragma once
#include <stdbool.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

enum { TR_TRACKS = 8, TR_PATTERNS = 16, TR_STEPS = 64, TR_LOCKS = 4, TR_SCOPE = 1024, TR_RATE = 48000 };

/// Un pas. len : durée en huitièmes de pas. lock : HARMONICS, TIMBRE, MORPH, DECAY ; négatif = celui de la piste.
typedef struct { uint8_t on, note, vel, prob, ratchet, slide, len, spare; float lock[TR_LOCKS]; } tr_step;

/// Les réglages d'une piste. Les quatre premiers se verrouillent par pas.
enum {
    TR_HARM, TR_TIMBRE, TR_MORPH, TR_DECAY, TR_COLOR,
    TR_FM_AMT, TR_TIMBRE_AMT, TR_MORPH_AMT,                 // -1 à 1 : l'enveloppe sur la hauteur, TIMBRE, MORPH
    TR_ENGINE,                                              // 0 à 23, l'ordre de Plaits
    TR_TUNE,                                                // demi-tons
    TR_AUX,                                                 // OUT → AUX
    TR_HOLD,                                                // 0 : percuté ; 1 : tenu tant que dure la note
    TR_GLIDE, TR_FILTER, TR_DRIVE, TR_DELAY, TR_REVERB, TR_PAN, TR_LEVEL, TR_MUTE,
    TR_LFO_RATE, TR_LFO_AMT, TR_LFO_DEST,
    TR_TRIM,                                                // le gain qui met les presets au même niveau
    TR_PARAMS
};
enum { TR_TEMPO, TR_SWING, TR_DLY_TIME, TR_DLY_FEED, TR_ROOM, TR_PUMP, TR_SATUR, TR_VOLUME, TR_GLOBALS };
enum { TR_LFO_RATES = 11, TR_DLY_TIMES = 11, TR_LFO_DESTS = 7 };
extern const float tr_lfo_steps[TR_LFO_RATES], tr_dly_steps[TR_DLY_TIMES];

/// À appeler une fois avant tout, ou pour repartir de zéro quand rien ne joue.
void tr_boot(void);
/// Le fil audio.
void tr_render(float *l, float *r, uint32_t frames);

// Le fil principal. Rend false si la file est pleine (rien n'a été envoyé).
bool tr_set(int track, int param, float v);
bool tr_set_global(int param, float v);
bool tr_set_step(int pattern, int track, int step, tr_step s);
bool tr_set_length(int pattern, int track, int length);
bool tr_play(bool on);
bool tr_rec(bool on);
/// Joue ce motif : tout de suite à l'arrêt, à la mesure suivante en lecture. La chaîne va de `pattern` à `last`.
bool tr_pattern(int pattern, int last);
bool tr_note(int track, int note, int vel);                 // vel 0 : relâcher
/// Pareil, depuis le fil MIDI.
bool tr_midi_note(int track, int note, int vel);

/// Un pas écrit par l'enregistrement en direct.
typedef struct { int32_t pattern, track, step; tr_step s; } tr_written;
bool tr_take_written(tr_written *w);

typedef struct {
    bool playing, rec;
    int32_t pattern, queued;                                // queued : -1 si rien n'attend
    double pos;                                             // en pas, depuis le début du motif
    int32_t step[TR_TRACKS];
    uint32_t hits[TR_TRACKS];
    float duck;                                             // le gain de la pompe
} tr_state_t;
tr_state_t tr_state(void);
/// Les crêtes depuis le dernier appel : huit pistes, puis gauche et droite.
void tr_peaks(float *out10);
/// L'onde d'une piste : les `n` derniers points (24 kHz).
void tr_scope(int track, float *out, int n);

// La prise : stéréo entrelacée.
void tr_record(bool on);
uint32_t tr_record_read(float *out, uint32_t frames);
bool tr_record_lost(void);

#ifdef __cplusplus
}
#endif
