// Tresse — le moteur : huit voix Plaits, séquenceur, effets. Tout tourne dans le fil audio, à 48 kHz.
#pragma once
#include <stdbool.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

enum { TR_TRACKS = 8, TR_PATTERNS = 16, TR_STEPS = 64, TR_LOCKS = 4, TR_SCOPE = 1024, TR_RATE = 48000 };

/// chord : 0, l'accord de la piste ; sinon celui du pas, 1 + la forme + TR_CHORDS × l'étalement (0 : celui de la piste, puis 1 à TR_VOICINGS).
/// strum : 0, l'égrené de la piste ; sinon celui du pas, 1 + des centièmes.
/// Un pas. len : durée en huitièmes de pas. spare : 0 toujours, 1 seulement pendant FILL, 2 jamais pendant FILL. lock : HARMONICS, TIMBRE, MORPH, DECAY ; négatif = celui de la piste.
typedef struct { uint8_t on, note, vel, prob, ratchet, slide, len, spare; float lock[TR_LOCKS]; uint8_t chord, strum; } tr_step;

/// Les réglages d'une piste. Les quatre premiers se verrouillent par pas.
enum {
    TR_HARM, TR_TIMBRE, TR_MORPH, TR_DECAY, TR_COLOR,
    TR_FM_AMT, TR_TIMBRE_AMT, TR_MORPH_AMT,                 // -1 à 1 : l'enveloppe sur la hauteur, TIMBRE, MORPH
    TR_ENGINE,                                              // 0 à 23, l'ordre de Plaits ; 24 : un WAV
    TR_TUNE,                                                // demi-tons
    TR_AUX,                                                 // OUT → AUX
    TR_HOLD,                                                // 0 : percuté ; 1 : tenu tant que dure la note
    TR_GLIDE, TR_FILTER, TR_DRIVE, TR_DELAY, TR_REVERB, TR_PAN, TR_LEVEL, TR_MUTE,
    TR_LFO_RATE, TR_LFO_AMT, TR_LFO_DEST,
    TR_TRIM,                                                // le gain qui met les presets au même niveau
    TR_LFO_SHAPE, TR_LFO2_RATE, TR_LFO2_AMT, TR_LFO2_DEST, TR_LFO2_SHAPE,
    TR_CHORD,                                               // 0 : une note ; sinon la forme de l'accord, bâti dans la gamme
    TR_VOICING,                                             // serré, deux renversements, ouvert, au plus près
    TR_STRUM,                                               // 0 à 1 : jusqu'à 80 ms d'une note à la suivante
    TR_CRUSH,                                               // BROYER : moins de bits et moins d'échantillons
    TR_STUTTER,                                             // BÉGAYER : 0 rien ; sinon la taille du morceau répété, tr_stutter_steps
    TR_BEATS,                                               // un WAV CALÉ : les temps que dure le fichier entier, sans changer de hauteur ; 0 : à sa vitesse
    TR_GRAIN,                                               // un WAV en GRAIN : 0 non, 1 le temps avance, 2 il est figé
    TR_PUSH,                                                // le groove : la piste pousse (-1) ou traîne (1), de TR_LEAN pas au plus
    TR_SWAY,                                                // son balancement, ajouté à TR_SWING : -1 l'annule, 1 mène à un demi-pas
    TR_HUMAN,                                               // la main humaine : TR_WOBBLE pas au plus de part et d'autre, et la force
    TR_BLEND,                                               // LE FONDU : 0, le son de la piste ; 1, son second oscillateur, tr_twin. Sans effet s'il n'y en a pas
    TR_PARAMS
};
#define TR_LEAN 0.4f
#define TR_WOBBLE 0.12f
enum { TR_TEMPO, TR_SWING, TR_DLY_TIME, TR_DLY_FEED, TR_ROOM, TR_PUMP, TR_SATUR, TR_VOLUME, TR_MACRO, TR_GLOBALS };
/// La vitesse d'un LFO va de -TR_LFO_LONG (16 mesures) à TR_LFO_RATES - 1 - TR_LFO_LONG ; 0 vaut 4 mesures depuis la première version, et y reste.
enum { TR_LFO_RATES = 13, TR_LFO_LONG = 2, TR_LFO_SHAPES = 7, TR_DLY_TIMES = 11, TR_LFO_DESTS = 9, TR_STUTTERS = 8 };
/// Un LFO, de -1 à 1, au tour `turn` et à la phase `phase` (0 à 1). Le hasard est le même à chaque PLAY.
/// 0 sinus, 1 triangle, 2 rampe qui monte, 3 rampe qui tombe, 4 carré, 5 hasard par paliers, 6 hasard lisse.
float tr_lfo(int shape, int turn, double phase, int track, int which);
extern const float tr_lfo_steps[TR_LFO_RATES], tr_dly_steps[TR_DLY_TIMES], tr_stutter_steps[TR_STUTTERS];   // en pas
/// BROYER : combien d'échantillons restent, de 1 (tous) à 1/32, et le nombre de paliers de chaque côté de zéro.
void tr_crush(float amount, float *keep, float *levels);

/// Le WAV d'une piste, quand son oscillateur est TR_WAV. HARMONICS le découpe en tranches égales ; MORPH choisit la tranche, ou le départ s'il est entier ;
/// TIMBRE : la part jouée ; AUX : la même à l'envers ; TENUE : en boucle tant que dure la note. À la note 60, il joue à sa vitesse.
/// TR_BEATS le cale sur le tempo : la note ne règle plus que sa hauteur, et OUT → AUX bascule à mi-course au lieu de fondre.
enum { TR_WAV = 24, TR_WAV_CUTS = 6, TR_WAV_ROOT = 60, TR_WAV_MAX = 180 * TR_RATE };
extern const int tr_wav_cuts[TR_WAV_CUTS];                  // 1, 2, 4, 8, 16, 32
/// Mono, 48 kHz ; copié. NULL ou 0 : plus rien. Fil principal.
bool tr_wav(int track, const float *mono, uint32_t frames);
/// Où en est la lecture, de 0 à 1 dans le fichier ; -1 : il se tait.
float tr_wav_head(int track);
/// En GRAIN, le WAV devient un nuage de petits morceaux. HARMONICS les disperse, et au-delà de la moitié en envoie à l'octave ; TIMBRE : leur taille ;
/// MORPH : l'endroit, qu'on peut promener quand le temps est figé ; OUT → AUX : combien se jouent à l'envers.
enum { TR_SPECKS = 8 };
/// Où sont les grains qui sonnent, de 0 à 1 dans le fichier ; -1 : personne.
void tr_wav_specks(int track, float *out);

/// L'heure de la lecture : `pos`, en pas depuis PLAY, s'entend à `host` ; une mesure commence tous les 16 pas après `start`. `step` : la durée d'un pas.
typedef struct { bool playing; double host, pos, start, step; } tr_clock;
tr_clock tr_clock_now(void);
// Ce qui entre par la carte son, d'un fil à l'autre. `host` : l'heure du premier échantillon.
bool tr_in_push(const float *mono, uint32_t frames, double host);      // le fil audio de l'entrée
uint32_t tr_in_pull(float *out, uint32_t most, double *host);           // un bloc à la fois ; 0 : rien de plus
void tr_in_clear(void);                                     // quand l'entrée est arrêtée

/// À appeler une fois avant tout, ou pour repartir de zéro quand rien ne joue.
void tr_boot(void);
/// Le fil audio.
void tr_render(float *l, float *r, uint32_t frames);

// Le fil principal. Rend false si la file est pleine (rien n'a été envoyé).
bool tr_set(int track, int param, float v);
/// Le second oscillateur d'une piste, avec ses propres réglages : ceux de TR_VOICED. Le filtre, les effets et les LFO restent communs.
/// TR_ENGINE à -1 : plus de second. Un mouvement ou une macro sur TIMBRE, par exemple, pousse les deux.
#define TR_VOICED (1ull << TR_HARM | 1 << TR_TIMBRE | 1 << TR_MORPH | 1 << TR_DECAY | 1 << TR_COLOR | 1 << TR_FM_AMT | 1 << TR_TIMBRE_AMT | 1 << TR_MORPH_AMT | 1 << TR_ENGINE | 1 << TR_TUNE | 1 << TR_AUX | 1 << TR_HOLD \
    | 1 << TR_TRIM | 1ull << TR_BEATS | 1ull << TR_GRAIN)
bool tr_twin(int track, int param, float v);
bool tr_twin_wav(int track, const float *mono, uint32_t frames);
bool tr_set_global(int param, float v);
bool tr_set_step(int pattern, int track, int step, tr_step s);
bool tr_set_length(int pattern, int track, int length);
// Les mouvements : dans un motif, un réglage de piste suit une ligne, un point par pas, du premier temps du motif.
// Là où il n'y a pas de point, c'est la valeur de tr_set.
#define TR_NO_POINT -100
/// Les réglages qui peuvent bouger : un bit chacun.
#define TR_MOVING (1 << TR_HARM | 1 << TR_TIMBRE | 1 << TR_MORPH | 1 << TR_DECAY | 1 << TR_COLOR | 1 << TR_FM_AMT | 1 << TR_TIMBRE_AMT | 1 << TR_MORPH_AMT | 1 << TR_AUX | 1 << TR_GLIDE \
    | 1 << TR_FILTER | 1 << TR_DRIVE | 1 << TR_PAN | 1 << TR_DELAY | 1 << TR_REVERB | 1 << TR_LEVEL | 1 << TR_LFO_AMT | 1 << TR_LFO2_AMT | 1ull << TR_CRUSH | 1ull << TR_STUTTER | 1ull << TR_BLEND)
bool tr_motion(int pattern, int track, int param, int step, float v);       // TR_NO_POINT : enlève le point
bool tr_motion_length(int pattern, int track, int param, int length);       // en pas, 64 au départ
/// Une main tient ce réglage : il obéit à tr_set, et non à sa ligne, jusqu'à ce qu'elle lâche.
bool tr_touch(int track, int param, bool on);
// MACRO : un seul bouton en tourne plusieurs. À 0, chacun est là où il est ; à 1, à son arrivée. Il s'ajoute aux mouvements.
/// Les boutons généraux qu'il peut viser : le retour de l'écho, la salle, la pompe, la chauffe.
#define TR_AIMING (1 << TR_DLY_FEED | 1 << TR_ROOM | 1 << TR_PUMP | 1 << TR_SATUR)
bool tr_macro_aim(int track, int param, float to);          // track TR_TRACKS : un bouton général ; TR_NO_POINT : ne le vise plus
bool tr_macro_ride(int pattern, int step, float v);         // la ligne de MACRO dans un motif, comme tr_motion
bool tr_macro_length(int pattern, int length);
bool tr_macro_touch(bool on);                               // une main tient MACRO : il quitte sa ligne
bool tr_play(bool on);
bool tr_rec(bool on);
/// Les touches à tenir. FILL : des variations ; ROULE : répète en boucle, de plus en plus serré ; FILTRE : coupe les aigus ;
/// ÉCHO : y jette tout sauf les grosses caisses ; BANDE : ralentit jusqu'à l'arrêt.
enum { TR_FILL, TR_ROLL, TR_SWEEP, TR_THROW, TR_TAPE, TR_HOLDS };
bool tr_hold(int which, bool on);
/// Joue ce motif : tout de suite à l'arrêt, à la mesure suivante en lecture. La chaîne va de `pattern` à `last`.
bool tr_pattern(int pattern, int last);
/// LA SCÈNE : au début de la prochaine mesure, les pistes de `which` se taisent si leur bit est dans `mute`, et reviennent sinon ; le motif (-1 : le même) part avec.
/// `id` revient dans tr_state().planned quand c'est fait. À l'arrêt, tout de suite.
bool tr_plan(int which, int mute, int pattern, int id);
/// La gamme commune. pitches : un bit par note, DO en premier ; 0 : aucune. free : un bit par piste qui n'y va pas.
/// Les percussions n'y vont jamais. Les pas gardent leurs notes : elles sont accordées au moment de sonner.
bool tr_scale(int pitches, int free);
/// La note de la gamme la plus proche ; à égalité, celle du dessous.
int tr_snap(int pitches, int note);
enum { TR_CHORDS = 11, TR_VOICINGS = 5, TR_VOICES = 4 };
/// Les notes de l'accord bâti sur `note` : elle d'abord, puis les autres en montant. Renvoie leur nombre.
int tr_chord(int kind, int voicing, int pitches, int root, int note, int *out);
/// La gamme où se bâtissent les accords, même quand la gamme commune est arrêtée.
bool tr_chord_scale(int pitches, int root);
/// L'accord des notes jouées à la main sur cette piste, écrit comme celui d'un pas, et leur égrené ; 0 : celui de la piste.
bool tr_hand(int track, int chord, int strum);
// Le morceau : des parties jouées dans l'ordre. Un tour dure la piste la plus longue du motif.
enum { TR_SONG = 64 };
/// Comment une partie finit. FILL, ROULEMENT, SANS KICK et ROULE prennent la dernière mesure, les deux filtres les deux dernières,
/// ÉCHO et BANDE les deux derniers temps, SILENCE le dernier.
enum { TR_EXIT_NONE, TR_EXIT_FILL, TR_EXIT_SNARE, TR_EXIT_KICK, TR_EXIT_OPEN, TR_EXIT_CLOSE, TR_EXIT_ECHO, TR_EXIT_ROLL, TR_EXIT_TAPE, TR_EXIT_HUSH, TR_EXITS };
/// mutes : un bit par piste qui se tait. leave : TR_EXIT_…
bool tr_song_part(int i, int pattern, int turns, int mutes, int leave);
/// Juste après tr_song_part : la partie dure `bars` mesures au lieu de ses tours, et prend le motif à sa mesure `from`. 0 : ses tours.
bool tr_song_span(int i, int bars, int from);
/// on : PLAY joue le morceau ; en lecture, il part à la mesure suivante. loop : il recommence, sinon la lecture s'arrête avec lui.
bool tr_song(int parts, bool on, bool loop);
/// Va à cette partie : à la mesure suivante en lecture ; à l'arrêt, PLAY partira d'elle.
bool tr_song_go(int i);
/// La partie en cours a changé de place dans la liste ; elle continue sans à-coup.
bool tr_song_moved(int now, int from);
bool tr_note(int track, int note, int vel);                 // vel 0 : relâcher
bool tr_taste(int track, int note, int vel);                // pareil, sans passer par l'arpégiateur

/// L'arpégiateur d'une piste.
enum {
    TR_ARP_ON, TR_ARP_MODE,                                 // mode 0 : égrène l'accord, le motif donne le rythme ; 1 : transpose le motif
    TR_ARP_ORDER, TR_ARP_RATE, TR_ARP_OCTAVES, TR_ARP_LATCH,
    TR_ARP_CHORD,                                           // 0 : les notes tenues ; sinon, l'accord bâti sur chacune
    TR_ARP_STEPS,                                           // les pas du séquenceur s'égrènent aussi, chacun jusqu'au suivant
    TR_ARP_GATE,                                            // 0 à 1 ; 0,5 : les durées du motif
    TR_ARP_DIR,                                             // avant, arrière, aller-retour, hasard
    TR_ARP_LENGTH, TR_ARP_LANE_VEL, TR_ARP_LANE_GATE, TR_ARP_LANE_PROB, TR_ARP_LANE_RATCHET,    // le motif, et la longueur propre de ses bandes (0 : la même)
    TR_ARP_PARAMS
};
enum { TR_ARP_ORDERS = 22, TR_ARP_RATES = 6, TR_ARP_CHORDS = 15, TR_ARP_STEPMAX = 32 };
bool tr_arp(int track, int param, float v);
/// Un pas du motif. note : 64 + l'écart en demi-tons ; len : sa durée en % ; slide : lié au suivant ; spare : 16 × période + tour (0 : toujours ; 1 : pendant FILL).
bool tr_arp_step(int track, int i, tr_step s);
/// Pareil, depuis le fil MIDI.
bool tr_midi_note(int track, int note, int vel);

/// Le MIDI qui sort : piste 1 à 8 sur les canaux 1 à 8, et l'horloge si on l'envoie. host : l'heure où l'envoyer, dans l'unité de tr_render_at.
typedef struct { double host; uint8_t size, data[3]; } tr_midi;
bool tr_midi_mode(bool notes, bool clock, bool follow);     // follow : la lecture et le tempo suivent l'horloge reçue
/// Ableton Link : tempo et mesure partagés avec les autres apps du réseau. startStop : le départ et l'arrêt aussi. Demande tr_render_at.
bool tr_link(bool on, bool startStop, float tempo);
int tr_link_peers(void);
bool tr_midi_next(tr_midi *m);                              // un seul fil lit
/// F8, FA, FB, FC, et F2 avec sa position. Depuis le fil MIDI.
bool tr_midi_realtime(int status, int value, double host);
/// Comme tr_render, en disant à quelle heure du Mac sonnera la première image, et la durée d'une image.
void tr_render_at(float *l, float *r, uint32_t frames, double host, double perFrame);

/// Un pas écrit par l'enregistrement en direct.
typedef struct { int32_t pattern, track, step; tr_step s; int32_t arp; } tr_written;     // arp : écrit par l'arpégiateur
bool tr_take_written(tr_written *w);
/// Une note jouée par les doigts, REC ou non. at : l'instant, en pas ; origin : où le motif a commencé ; run : change à chaque PLAY, STOP ou saut.
typedef struct { double at, origin; int32_t run, playing, track, up; tr_step s; int32_t arp; } tr_played;       // up : la touche remonte ; arp : vient de l'arpégiateur
bool tr_take_played(tr_played *p);

typedef struct {
    bool playing, rec;
    int32_t pattern, queued;                                // queued : -1 si rien n'attend
    double pos;                                             // en pas, depuis le début du motif
    int32_t step[TR_TRACKS];
    uint32_t hits[TR_TRACKS];
    int32_t arp[TR_TRACKS], note[TR_TRACKS];                // le pas de l'arpège et sa note ; -1 s'il se tait
    float tempo; int32_t sync;                              // le tempo joué ; 0 : le nôtre ; 1 : attend une horloge MIDI ; 2 : la suit ; 3 : Ableton Link
    float duck;                                             // le gain de la pompe
    int32_t form[TR_TRACKS];                                // et son accord, écrit comme celui d'un pas
    int32_t heard[TR_TRACKS];                               // la dernière hauteur partie, TON compris
    double lfo[2 * TR_TRACKS];                              // les deux LFO de chaque piste, en tours depuis PLAY
    int32_t passage;                                        // TR_EXIT_… en train de se jouer
    int32_t song, turn, songNext, songFrom;                 // la partie en cours et ses tours finis ; celle qui attend ; celle d'où part PLAY. -1 : aucune
    int32_t planned;                                        // le dernier tr_plan accompli
} tr_state_t;
tr_state_t tr_state(void);
/// Les crêtes depuis le dernier appel : huit pistes, puis gauche et droite.
void tr_peaks(float *out10);
/// L'onde d'une piste : les `n` derniers points (24 kHz).
void tr_scope(int track, float *out, int n);

// La prise, calée sur la lecture : elle part sur un début de mesure (16 pas) et dure un nombre entier de mesures.
#define TR_STEMS 9                                          // les huit pistes, puis l'écho et la réverbération ensemble
/// bars : 0 = jusqu'à tr_take_end. halt : la lecture s'arrête avec la prise. split : garde aussi les pistes séparées. Fil principal.
bool tr_take(int bars, bool halt, bool split);
/// Termine à la fin de la mesure en cours, ou tout de suite. Une prise qui attend encore est annulée.
bool tr_take_end(bool now);
typedef struct {
    int32_t phase;                                          // 0 : rien ; 1 : attend la mesure ; 2 : enregistre
    int32_t bars;                                           // mesures prévues, 0 si libre ; une fois finie, mesures prises
    double at;                                              // mesures écoulées
    bool cut;                                               // arrêtée en pleine mesure
} tr_take_info;
tr_take_info tr_take_state(void);
/// Ce qui a été pris, en stéréo entrelacée.
uint32_t tr_record_read(float *out, uint32_t frames);
/// Les pistes séparées, aux mêmes instants : TR_STEMS paires gauche-droite par échantillon.
uint32_t tr_stems_read(float *out, uint32_t frames);
bool tr_record_lost(void);

#ifdef __cplusplus
}
#endif
