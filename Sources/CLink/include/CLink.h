// Ableton Link, vu du moteur. Ce module s'appuie sur du code sous GPL v2 ou plus récente (upstream/).
// Les instants sont ceux de mach_absolute_time. Une mesure vaut quatre noires.
#pragma once
#include <stdbool.h>
#ifdef __cplusplus
extern "C" {
#endif
// Le fil principal.
void lk_enable(bool on, double tempo);      // seul, on garde ce tempo ; sinon, celui de la session l'emporte
void lk_start_stop(bool on);                // partager aussi le départ et l'arrêt
int lk_peers(void);
// Le fil audio. lk_capture d'abord, à chaque rendu.
void lk_capture(void);
double lk_tempo(void);
void lk_set_tempo(double bpm, double at);
double lk_beat(double at);
void lk_play(double at);                    // la noire 0 tombe tout de suite si l'on est seul, sinon au prochain début de mesure
void lk_align(double beat, double at);      // on joue déjà : seul, la session se cale sur nous
void lk_stop(double at);
bool lk_shares_start(void);
bool lk_playing(void);
void lk_join(void);                         // la noire 0 tombe au départ demandé par un autre
#ifdef __cplusplus
}
#endif
