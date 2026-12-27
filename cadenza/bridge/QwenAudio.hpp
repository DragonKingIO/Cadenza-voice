#pragma once
#include "QwenWeights.hpp"

#include "sherpa-onnx/csrc/offline-stream.h"
#include "sherpa-onnx/csrc/qwen-asr-tokenizer.h"
#include <memory>
#include <array>
#include <dispatch/dispatch.h>

namespace sherpa_onnx {
void NormalizeWhisperFeatures(float *, int32_t, int32_t);
}

namespace cq {
struct Audio {
    std::unique_ptr<sherpa_onnx::QwenAsrTokenizer> tokenizer;
    std::vector<int64_t> head, tail, draftHeader;
    int64_t end = -1, delimiter = -1, comma = -1;

    int workers = 1;

    void open(NSString *dir, int threads) {
        require(threads >= 1 && threads <= 4);
        workers = threads;
        auto file = [&](NSString *s) { return [dir stringByAppendingPathComponent:s]; };
        verified(file(@"tokenizer/tokenizer_config.json"), 12487,
                 "4942d005604266809309cabc9f4e9cb89ce855d59b14681fdc0e1cc62ea26c4c");
        verified(file(@"tokenizer/vocab.json"), 2776833,
                 "ca10d7e9fb3ed18575dd1e277a2579c16d108e32f27439684afa0e10b1440910");
        verified(file(@"tokenizer/merges.txt"), 1671853,
                 "8831e4f1a044471340f7c0a83d7bd71306a5b867e95fd870f74d0c5308a904d5");
        tokenizer =
            std::make_unique<sherpa_onnx::QwenAsrTokenizer>(file(@"tokenizer").fileSystemRepresentation);
        head = tokenizer->Encode("<|im_start|>system\n<|im_end|>\n<|im_start|>user\n<|audio_start|>");
        tail = tokenizer->Encode("<|audio_end|><|im_end|>\n<|im_start|>assistant\n");
        end = tokenizer->GetEosTokenId();
        const auto pause = tokenizer->Encode("，");
        if (pause.size() == 1)
            comma = pause.front();
        delimiter = tokenizer->GetTokenId("<asr_text>");
        require(end > 0 && delimiter > 0 && !head.empty() && !tail.empty());
        // A speculative continuation, never a forced language. Only the model's
        // own greedy predictions may advance the accepted prompt.
        draftHeader = tokenizer->Encode("language Chinese");
        draftHeader.push_back(delimiter);
    }

    static std::vector<float> frameBlock(const float *pcm, int count) {
        sherpa_onnx::WhisperTag tag;
        tag.dim = 128;
        tag.align_to_stft_center = true;
        sherpa_onnx::OfflineStream stream(tag);
        stream.AcceptWaveform(16000, pcm, count);
        return stream.GetFrames();
    }

    // Every centered 400-sample window has its origin on the 160-sample
    // grid. Two extra hops on each interior edge supply all real samples
    // that a retained frame can read. Only the outer edges use reflection.
    static std::vector<float> splitFrames(const float *pcm, int count, int tasks) {
        constexpr int hop = 160, margin = 2, dim = 128;
        if (tasks < 2 || tasks > 4 || count < tasks * 12000)
            return {};
        const int hops = count / hop;
        std::array<std::vector<float>, 4> blocks;
        auto *parts = blocks.data();
        dispatch_apply(tasks, DISPATCH_APPLY_AUTO, ^(size_t index) {
            const int n = int(index);
            const int begin = n ? hops * n / tasks - margin : 0;
            const int stop = n + 1 == tasks ? count : (hops * (n + 1) / tasks + margin) * hop;
            try {
                parts[n] = frameBlock(pcm + begin * hop, stop - begin * hop);
            } catch (...) {
                // The caller can retry the complete waveform on one thread.
            }
        });
        std::vector<float> frames;
        frames.reserve(hops * dim);
        for (int n = 0; n < tasks; ++n) {
            const auto &part = blocks[n];
            const size_t left = n ? margin * dim : 0;
            const size_t right = n + 1 == tasks ? part.size() :
                left + (hops * (n + 1) / tasks - hops * n / tasks) * dim;
            if (part.size() % dim != 0 || right <= left || right > part.size())
                return {};
            frames.insert(frames.end(), part.begin() + left, part.begin() + right);
        }
        if (frames.size() != size_t(hops) * dim)
            return {};
        return frames;
    }

    // Normalize exactly once, after joining in sample order. Keep the serial
    // path for short clips and respect the decoder's existing thread limit.
    std::vector<float> features(const float *pcm, int count) const {
        require(pcm && count > 0 && count <= 400000);
        const int tasks = std::min(workers, count / 12000);
        auto f = tasks > 1 ? splitFrames(pcm, count, tasks) : std::vector<float>{};
        if (f.empty())
            f = frameBlock(pcm, count);
        if (f.size() < 256 || f.size() % 128)
            return {};
        const int frames = int(f.size() / 128);
        sherpa_onnx::NormalizeWhisperFeatures(f.data(), frames, 128);
        return f;
    }
};
} // namespace cq
