#include "CLink.h"
#include <ableton/Link.hpp>
#include <atomic>
#include <cmath>
#include <optional>

namespace {
std::atomic<ableton::Link *> made{nullptr};        // créé à la première utilisation : sans Link, rien ne touche au réseau
std::optional<ableton::Link::SessionState> state;  // au fil audio
std::chrono::microseconds when(double ticks) { return made.load()->clock().ticksToMicros(uint64_t(std::max(0.0, ticks))); }
}

void lk_enable(bool on, double tempo) {
    ableton::Link *l = made.load();
    if (!l) { if (!on) return; l = new ableton::Link(tempo); made = l; }
    if (on && !l->isEnabled()) { auto s = l->captureAppSessionState(); s.setTempo(tempo, l->clock().micros()); l->commitAppSessionState(s); }
    l->enable(on);
}
void lk_start_stop(bool on) { if (auto *l = made.load()) l->enableStartStopSync(on); }
int lk_peers(void) { auto *l = made.load(); return l && l->isEnabled() ? int(l->numPeers()) : 0; }

void lk_capture(void) { state.emplace(made.load()->captureAudioSessionState()); }
double lk_tempo(void) { return state->tempo(); }
void lk_set_tempo(double bpm, double at) { state->setTempo(bpm, when(at)); made.load()->commitAudioSessionState(*state); }
double lk_beat(double at) { return state->beatAtTime(when(at), 4); }
void lk_play(double at) {
    if (lk_shares_start()) state->setIsPlayingAndRequestBeatAtTime(true, when(at), 0, 4); else state->requestBeatAtTime(0, when(at), 4);
    made.load()->commitAudioSessionState(*state);
}
void lk_align(double beat, double at) { state->requestBeatAtTime(beat, when(at), 4); made.load()->commitAudioSessionState(*state); }
void lk_stop(double at) { if (!lk_shares_start()) return; state->setIsPlaying(false, when(at)); made.load()->commitAudioSessionState(*state); }
bool lk_shares_start(void) { return made.load()->isStartStopSyncEnabled(); }
bool lk_playing(void) { return state->isPlaying(); }
void lk_join(void) { state->requestBeatAtStartPlayingTime(0, 4); made.load()->commitAudioSessionState(*state); }
