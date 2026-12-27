#pragma once

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// A decoder is used serially. The callback is synchronous and never retained.
// The caller owns the returned UTF-8 string and releases it with free().
// An empty string is a valid no-speech result.
// NULL requests an unchanged CPU retry, except when cancellation was requested.
typedef struct CadenzaQwen CadenzaQwen;
typedef bool (*CadenzaQwenStop)(void *context);
// Optional observer for complete, short Mandarin clips. UTF-8 pointers are
// borrowed only during this synchronous call. The first entry is the winner.
typedef struct {
    const char *text;
    float gap;
    // Positive when this token led the preceding ranked token before
    // the final feed-forward update. Zero if not measured.
    float earlierLead;
    // Relative to the greedy token after layer 24. Zero when unavailable.
    float contextLead;
} CadenzaQwenChoice;
typedef void (*CadenzaQwenObserve)(void *context, const CadenzaQwenChoice *choices, int32_t count);
// Offset counts generated text tokens, excluding the language header.
// Only the opening callback can receive up to 16 choices. Prefix is supplied
// solely for a near tie after a pause. All strings are borrowed for this call.
// Calls may skip steps. Return 0 to keep the winner. Pointers are borrowed
// only for this synchronous call.
typedef int32_t (*CadenzaQwenSelect)(void *context, int32_t offset, const char *previous, const char *prefix,
                                     const CadenzaQwenChoice *choices, int32_t count);
CadenzaQwen *CadenzaQwenCreate(const char *modelDirectory, const char *shaderFile, int32_t threads);
void CadenzaQwenDestroy(CadenzaQwen *model);
// Calibration is only for complete short clips, never for pieces of a long utterance.
char *CadenzaQwenDecode(CadenzaQwen *model, const float *pcm, int32_t count, bool calibrate,
                        CadenzaQwenStop stop, void *context, CadenzaQwenObserve observe,
                        CadenzaQwenSelect selectChoice);

#ifdef __cplusplus
}
#endif
