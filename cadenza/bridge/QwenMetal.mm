#include <future>
#include "QwenMetal.h"

#import <Metal/Metal.h>
#include <array>
#include <optional>
#include <utility>
#import <Accelerate/Accelerate.h>

#include "QwenAudio.hpp"

namespace cq {
using Buffer = id<MTLBuffer>;
using Encoder = id<MTLComputeCommandEncoder>;
using Pipeline = id<MTLComputePipelineState>;
constexpr uint32_t hidden = 1024, classes = 151936, maxPrompt = 352, maxContext = 1024, maxTokens = 512;

// The draft has three tokens. Its verification also yields the first text
// prediction. The shader reads exactly four rows and shares their weights.
constexpr uint32_t draftTokens = 3;

struct Dims {
    uint32_t rows, inner, cols, offset;
};

struct Matrix {
    Buffer w, meta;
    uint32_t in = 0, out = 0;
};

struct Layer {
    Matrix qkv, output, gateUp, down;
    Buffer norm, headNorm, postNorm, keys, values;
};

struct AudioLayer {
    Matrix qkv, output, ff1, ff2;
    Buffer inputNorm, finalNorm, bqkv, bout, bff1, bff2;
};

struct Decoder {
    Pipeline audioNorm, audioBias, audioAttention, audioCalibrate, conv1, conv;
    Buffer w1, w2, w3, b1, b2, b3, proj, mel, f1, f2;
    std::array<AudioLayer, 18> tower;
    Buffer position, afterNorm, bp1, bp2;
    Matrix p1, p2;
    id<MTLDevice> device;
    id<MTLCommandQueue> queue;
    Pipeline pack, vec, promptHead, mat, rms, rope, attention, gate;
    Buffer trig, x, delta, normalized, both, q, attended, gated, logits, finalNorm;
    std::array<Layer, 28> layers;
    Matrix head;
    std::vector<uint8_t> embeddings;
    float embScale = 0, embZero = 0;

    Buffer buffer(size_t bytes) const {
        Buffer b = [device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
        require(b != nil);
        return b;
    }

    static void run(Encoder e, uint32_t groups, uint32_t threads, uint32_t rows = 1) {
        [e dispatchThreadgroups:MTLSizeMake(groups, rows, 1)
            threadsPerThreadgroup:MTLSizeMake(threads, 1, 1)];
    }

    static void finish(id<MTLCommandBuffer> cmd, Encoder e) {
        [e endEncoding];
        [cmd commit];
        [cmd waitUntilCompleted];
        require(cmd.status == MTLCommandBufferStatusCompleted && cmd.error == nil);
    }

    static void bind(Encoder enc, Pipeline state, std::initializer_list<Buffer> buffers) {
        [enc setComputePipelineState:state];
        NSUInteger i = 0;
        for (Buffer b : buffers)
            [enc setBuffer:b offset:0 atIndex:i++];
    }

    // Loading used to wait for 307 separate transposes. Encode several
    // independent blocks together, but never keep a whole model's staging
    // buffers alive. The command buffer retains inputs across autorelease
    // pools. A single large projection gets its own command.
    struct WeightBatch {
        static constexpr size_t limit = 8u * 1024 * 1024;
        id<MTLCommandBuffer> command = nil;
        Encoder encoder = nil;
        size_t bytes = 0;

        WeightBatch() = default;
        WeightBatch(const WeightBatch &) = delete;
        WeightBatch &operator=(const WeightBatch &) = delete;
        ~WeightBatch() {
            // If a weight is invalid, discard any unsent work.
            if (encoder) [encoder endEncoding];
        }

        void flush() {
            if (!encoder) return;
            [encoder endEncoding];
            encoder = nil;
            [command commit];
            [command waitUntilCompleted];
            require(command.status == MTLCommandBufferStatusCompleted && command.error == nil);
            command = nil;
            bytes = 0;
        }

        Encoder next(id<MTLCommandQueue> queue, size_t count) {
            if (bytes && count > limit - bytes) flush();
            if (!encoder) {
                command = [queue commandBuffer];
                encoder = [command computeCommandEncoder];
                require(command && encoder);
            }
            bytes += count;
            return encoder;
        }
    };

    // At load time transpose each [input,output] block once. Combining
    // projections with identical input eliminates two dispatches per layer.
    Matrix matrix(WeightBatch &batch, const Weights &weights, uint32_t input,
                  std::initializer_list<std::pair<int, uint32_t>> parts) const {
        uint32_t output = 0;
        for (const auto &p : parts)
            output += p.second;
        Matrix m{buffer(size_t(input) * output), buffer(output * 2 * sizeof(float)), input, output};
        uint32_t base = 0;
        for (const auto &part : parts)
            @autoreleasepool {
                auto name = "onnx::MatMul_" + std::to_string(part.first);
                uint32_t n = part.second;
                const auto src = weights[name + "_quantized"].raw(input, n);
                std::vector<float> scales(n), zeros(n);
                weights[name + "_scale"].floats(scales.data(), n);
                weights[name + "_zero_point"].zeroPoints(zeros.data(), n);
                float *p = (float *)m.meta.contents + 2 * base;
                for (uint32_t i = 0; i < n; ++i) {
                    p[i * 2] = scales[i];
                    p[i * 2 + 1] = zeros[i];
                }
                auto e = batch.next(queue, size_t(input) * n);
                Buffer original = [device newBufferWithBytes:src
                                                      length:size_t(input) * n
                                                     options:MTLResourceStorageModeShared];
                require(original != nil);
                bind(e, pack, {original, m.w});
                [e setBufferOffset:size_t(base) * input atIndex:1];
                Dims shape{0, input, n, weights[name + "_quantized"].kind == 3 ? 128u : 0u};
                [e setBytes:&shape length:sizeof(shape) atIndex:2];
                [e dispatchThreads:MTLSizeMake(n / 4, input / 4, 1)
                    threadsPerThreadgroup:MTLSizeMake(16, 16, 1)];
                if (batch.bytes >= WeightBatch::limit) batch.flush();
                base += n;
            }
        return m;
    }

    void open(NSString *dir, NSString *shaderPath, std::future<std::unique_ptr<Weights>> &pending) {
        device = MTLCreateSystemDefaultDevice();
        require(device && [device supportsFamily:MTLGPUFamilyApple7] && device.hasUnifiedMemory);
        queue = [device newCommandQueue];
        require(queue != nil);
        NSError *err = nil;
        NSString *source = [NSString stringWithContentsOfFile:shaderPath
                                                     encoding:NSUTF8StringEncoding
                                                        error:&err];
        require(source.length > 0);
        auto opts = [MTLCompileOptions new];
        opts.languageVersion = MTLLanguageVersion3_1;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 150000
        if (@available(macOS 15.0, *))
            opts.mathMode = MTLMathModeSafe;
        else
#endif
            opts.fastMathEnabled = NO;
        id<MTLLibrary> lib = [device newLibraryWithSource:source options:opts error:&err];
        require(lib != nil);
        auto kernel = [&](NSString *name) {
            id<MTLFunction> fn = [lib newFunctionWithName:name];
            require(fn != nil);
            Pipeline p = [device newComputePipelineStateWithFunction:fn error:nil];
            require(p && p.threadExecutionWidth == 32 && p.maxTotalThreadsPerThreadgroup >= 256);
            return p;
        };
        pack = kernel(@"cq_pack");
        vec = kernel(@"cq_vector");
        promptHead = kernel(@"cq_prompt_head");
        audioCalibrate = kernel(@"cq_audio_calibrate");
        mat = kernel(@"cq_matrix");
        rms = kernel(@"cq_rms");
        rope = kernel(@"cq_rope");
        attention = kernel(@"cq_attention");
        gate = kernel(@"cq_gate");
        @autoreleasepool {
            openConvolution(dir, kernel);
        }
        @autoreleasepool {
            openAudio(dir, kernel);
        }
        WeightBatch batch;
        auto mapped = pending.get();
        const auto &weights = *mapped;
        auto emb = weights["thinker.model.embed_tokens.weight_quantized"].raw(classes, hidden);
        embeddings.assign(emb, emb + size_t(classes) * hidden);
        weights["thinker.model.embed_tokens.weight_scale"].floats(&embScale, 1);
        weights["thinker.model.embed_tokens.weight_zero_point"].zeroPoints(&embZero, 1);
        for (int i = 0; i < 28; i++)
            @autoreleasepool {
                Layer &l = layers[i];
                const std::string base = "thinker.model.layers." + std::to_string(i) + ".";
                l.norm = buffer(hidden * 4);
                l.postNorm = buffer(hidden * 4);
                l.headNorm = buffer(256 * 4);
                weights[base + "input_layernorm.weight"].floats((float *)l.norm.contents, hidden);
                weights[base + "post_attention_layernorm.weight"].floats((float *)l.postNorm.contents,
                                                                         hidden);
                weights[base + "self_attn.q_norm.weight"].floats((float *)l.headNorm.contents, 128);
                weights[base + "self_attn.k_norm.weight"].floats((float *)l.headNorm.contents + 128, 128);
                l.keys = buffer(maxContext * hidden * 4);
                l.values = buffer(maxContext * hidden * 4);
                // These numeric initializer names belong only to the pinned export.
                int first = 8897 + 32 * i;
                l.qkv = matrix(batch, weights, hidden, {{first, 2048}, {first + 1, 1024}, {first + 2, 1024}});
                l.output = matrix(batch, weights, 2048, {{first + 20, 1024}});
                l.gateUp = matrix(batch, weights, hidden, {{first + 21, 3072}, {first + 22, 3072}});
                l.down = matrix(batch, weights, 3072, {{first + 23, 1024}});
            }
        head = matrix(batch, weights, hidden, {{9785, classes}});
        batch.flush();
        finalNorm = buffer(hidden * 4);
        weights["thinker.model.norm.weight"].floats((float *)finalNorm.contents, hidden);
        trig = buffer(maxContext * 128 * 4);
        auto cs = (float *)trig.contents;
        for (int pos = 0; pos < maxContext; ++pos)
            for (int i = 0; i < 64; ++i) {
                float angle = float(pos) * float(pow(1000000.0, -double(i) / 64.0));
                *cs++ = cosf(angle);
                *cs++ = sinf(angle);
            }
        x = buffer(maxPrompt * hidden * 4);
        delta = buffer(x.length);
        normalized = buffer(x.length);
        both = buffer(maxPrompt * 6144 * 4);
        q = buffer(maxPrompt * 2048 * 4);
        attended = buffer(q.length);
        gated = buffer(maxPrompt * 3072 * 4);
        logits = buffer((draftTokens + 1) * classes * sizeof(float));
    }

    // Four 1 s patches share a fixed scratch allocation at every clip length.
    static constexpr uint32_t batchSize = 4;

    template <class F> void openConvolution(NSString *dir, F kernel) {
        conv1 = kernel(@"cq_front");
        conv = kernel(@"cq_conv");
        Weights w([dir stringByAppendingPathComponent:@"conv_frontend.onnx"], Weights::Part::convolution);
        auto layer = [&](int index, __strong Buffer &weight, __strong Buffer &bias) {
            auto name = "audio_tower.conv2d" + std::to_string(index);
            bias = buffer(480 * 4);
            w[name + ".bias"].floats((float *)bias.contents, 480);
            int channels = index == 1 ? 1 : 480;
            std::vector<float> tmp(channels * 480 * 9);
            w[name + ".weight"].floats(tmp.data(), tmp.size());
            weight = buffer(tmp.size() * 4);
            float *p = (float *)weight.contents;
            for (int o = 0; o < 480; ++o)
                for (int t = 0; t < 9; ++t)
                    for (int c = 0; c < channels; ++c)
                        p[index == 1 ? t * 480 + o : (o * 9 + t) * channels + c] =
                            tmp[(o * channels + c) * 9 + t];
        };
        layer(1, w1, b1);
        layer(2, w2, b2);
        layer(3, w3, b3);
        std::vector<float> tmp(7680 * 896);
        w["onnx::MatMul_457"].floats(tmp.data(), tmp.size());
        proj = buffer(tmp.size() * 4);
        float *p = (float *)proj.contents;
        for (int o = 0; o < 896; o += 32)
            for (int c = 0; c < 480; ++c)
                for (int f = 0; f < 16; ++f)
                    for (int a = 0; a < 32; ++a)
                        p[(o + a) * 7680 + f * 480 + c] = tmp[(c * 16 + f) * 896 + o + a];
        mel = buffer(26 * 12800 * 4);
        f1 = buffer(batchSize * 3200 * 480 * 4);
        f2 = buffer(batchSize * 800 * 480 * 4);
    }

    // Only the real frames of the final patch can contribute to attention.
    std::vector<float> convolve(const std::vector<float> &f) {
        if (f.empty())
            return {};
        uint32_t frames = uint32_t(f.size() / 128);
        uint32_t blocks = (frames + 99) / 100, valid = 13 * (frames / 100) + (frames % 100 + 7) / 8;
        require(blocks > 0 && blocks <= 26 && f.size() == frames * 128 && 13 * blocks <= maxPrompt);
        memcpy(mel.contents, f.data(), f.size() * 4);
        memset((float *)mel.contents + f.size(), 0, (blocks * 12800 - f.size()) * 4);
        auto cmd = [queue commandBuffer];
        auto e = [cmd computeCommandEncoder];
        require(cmd && e);
        for (uint32_t base = 0; base < blocks; base += batchSize) {
            uint32_t batch = std::min(batchSize, blocks - base);
            bind(e, conv1, {mel, w1, b1, f1});
            if (base)
                [e setBufferOffset:base * 12800 * 4 atIndex:0];
            run(e, 3200 * batch, 128);
            auto stage = [&](Buffer input, Buffer w, Buffer b, Buffer output, Dims d) {
                bind(e, conv, {input, w, b, output});
                if (d.offset == 0 && base)
                    [e setBufferOffset:base * 13 * 896 * 4 atIndex:3];
                [e setBytes:&d length:sizeof(d) atIndex:4];
                run(e, d.cols / 32, 128, (d.rows + 31) / 32);
            };
            stage(f1, w2, b2, f2, {batch * 800, 4320, 480, 25});
            stage(f2, w3, b3, f1, {batch * 208, 4320, 480, 13});
            stage(f1, proj, b3, delta, {batch * 13, 7680, 896, 0});
        }
        finish(cmd, e);
        const auto *out = (float *)delta.contents;
        return {out, out + valid * 896};
    }

    template <class F> void openAudio(NSString *dir, F kernel) {
        audioNorm = kernel(@"cq_audio_norm");
        audioAttention = kernel(@"cq_audio_attention");
        audioBias = kernel(@"cq_audio_bias");
        WeightBatch batch;
        Weights w([dir stringByAppendingPathComponent:@"encoder.int8.onnx"], Weights::Part::encoder);
        require(w.positional.size >= 13 * 896 * 4);
        position = buffer(13 * 896 * 4);
        memcpy(position.contents, w.positional.p, 13 * 896 * 4);
        auto params = [&](std::string base, std::initializer_list<std::string> keys, int width = 896) {
            Buffer b = buffer(width * 4 * keys.size());
            auto dst = (float *)b.contents;
            for (auto &key : keys) {
                w["backend.audio_tower." + base + key].floats(dst, width);
                dst += width;
            }
            return b;
        };
        for (int i = 0; i < 18; ++i)
            @autoreleasepool {
                AudioLayer &l = tower[i];
                auto name = "layers." + std::to_string(i) + ".";
                l.inputNorm = params(name, {"self_attn_layer_norm.weight", "self_attn_layer_norm.bias"});
                l.finalNorm = params(name, {"final_layer_norm.weight", "final_layer_norm.bias"});
                l.bqkv = params(name + "self_attn.", {"q_proj.bias", "k_proj.bias", "v_proj.bias"});
                l.bout = params(name, {"self_attn.out_proj.bias"});
                l.bff1 = params(name, {"fc1.bias"}, 3584);
                l.bff2 = params(name, {"fc2.bias"});
                const int first = 2062 + 13 * i;
                l.qkv = matrix(batch, w, 896, {{first, 896}, {first + 7, 896}, {first + 8, 896}});
                l.output = matrix(batch, w, 896, {{first + 10, 896}});
                l.ff1 = matrix(batch, w, 896, {{first + 11, 3584}});
                l.ff2 = matrix(batch, w, 3584, {{first + 12, 896}});
            }
        afterNorm = params("", {"ln_post.weight", "ln_post.bias"});
        p1 = matrix(batch, w, 896, {{2299, 896}});
        p2 = matrix(batch, w, 896, {{2300, 1024}});
        batch.flush();
        bp1 = params("", {"proj1.bias"});
        bp2 = params("", {"proj2.bias"}, 1024);
    }

    enum class AudioPass { standard, calibrated, resume };
    static constexpr size_t firstCalibratedLayer = 13;
    static constexpr uint32_t audioWindow = 104;

    std::vector<float> encode(const std::vector<float> &f, AudioPass pass) {
        if (f.empty())
            return {};
        const uint32_t rows = uint32_t(f.size() / 896);
        require(rows > 0 && rows <= maxPrompt && rows * 896 == f.size());
        // After convolution f1/f2 are idle. Keep only the two residual inputs
        // at the first changed layer, and only until this utterance is cleared.
        const size_t bytes = f.size() * sizeof(float);
        const bool resume = pass == AudioPass::resume;
        if (pass != AudioPass::standard)
            require(rows <= audioWindow && f1.length >= bytes && f2.length >= bytes);
        if (resume) {
            memcpy(x.contents, f1.contents, bytes);
            memcpy(delta.contents, f2.contents, bytes);
        } else {
            memcpy(delta.contents, f.data(), bytes);
        }
        auto cmd = [queue commandBuffer];
        auto e = [cmd computeCommandEncoder];
        require(cmd && e);
        auto norm = [&](Buffer bias, Buffer params, uint32_t first = 0) {
            bind(e, audioNorm, {delta, x, bias, params, normalized});
            [e setBytes:&first length:4 atIndex:5];
            run(e, rows, 224);
        };
        auto bias = [&](Buffer data, Buffer b, uint32_t width) {
            bind(e, audioBias, {data, b});
            [e setBytes:&width length:4 atIndex:2];
            run(e, width / 32, 32, rows);
        };
        Buffer carry = resume ? tower[firstCalibratedLayer - 1].bff2 : position;
        for (size_t layer = resume ? firstCalibratedLayer : 0; layer < tower.size(); ++layer) {
            if (pass == AudioPass::calibrated && layer == firstCalibratedLayer) {
                [e endEncoding];
                auto blit = [cmd blitCommandEncoder];
                require(blit != nil);
                [blit copyFromBuffer:x sourceOffset:0 toBuffer:f1 destinationOffset:0 size:bytes];
                [blit copyFromBuffer:delta sourceOffset:0 toBuffer:f2 destinationOffset:0 size:bytes];
                [blit endEncoding];
                e = [cmd computeCommandEncoder];
                require(e != nil);
            }
            const auto &l = tower[layer];
            norm(carry, l.inputNorm, carry == position);
            linear(e, l.qkv, normalized, both, rows);
            bind(e, audioAttention, {both, l.bqkv, attended});
            [e setBytes:&rows length:4 atIndex:3];
            run(e, 14, 128, rows);
            linear(e, l.output, attended, delta, rows);
            norm(l.bout, l.finalNorm);
            linear(e, l.ff1, normalized, both, rows);
            bias(both, l.bff1, 896);
            // Restrict rounding to the final five feed-forward inputs. Earlier
            // attention, residuals and all decoder arithmetic stay in float.
            if (pass == AudioPass::calibrated && layer >= firstCalibratedLayer) {
                uint32_t vectors = rows * l.ff2.in / 4;
                bind(e, audioCalibrate, {both});
                [e setBytes:&vectors length:sizeof(vectors) atIndex:1];
                run(e, 1, 256);
            }
            linear(e, l.ff2, both, delta, rows);
            carry = l.bff2;
        }
        norm(carry, afterNorm);
        linear(e, p1, normalized, both, rows);
        bias(both, bp1, 224);
        linear(e, p2, both, delta, rows);
        bias(delta, bp2, 256);
        finish(cmd, e);
        auto v = (float *)delta.contents;
        return {v, v + rows * 1024};
    }

    void linear(Encoder e, const Matrix &m, Buffer input, Buffer output, uint32_t rows,
                uint32_t skip = 0) const {
        bind(e, rows == 1 ? vec : mat, {input, m.w, m.meta, output});
        if (skip)
            [e setBufferOffset:skip * m.in * 4 atIndex:0];
        Dims d{rows, m.in, m.out, 0};
        [e setBytes:&d length:sizeof(d) atIndex:4];
        if (rows == 1)
            run(e, m.out / 4, 128);
        else
            run(e, m.out / 32, 128, (rows + 31) / 32);
    }

    void normalize(Encoder e, Buffer scale, uint32_t rows, uint32_t add) const {
        bind(e, rms, {x, delta, scale, normalized});
        [e setBytes:&add length:4 atIndex:4];
        run(e, rows, 256);
    }

    void embed(int64_t id, uint32_t row) {
        require(id >= 0 && id < classes && row < maxPrompt);
        const uint8_t *src = embeddings.data() + size_t(id) * hidden;
        float *dst = (float *)x.contents + row * hidden;
        for (int i = 0; i < hidden; ++i)
            dst[i] = (float(src[i]) - embZero) * embScale;
    }

    // A prompt writes the entire prefix once. Every following token extends
    // the causal key/value cache by one position, without rebuilding the prefix.
    uint32_t usedContext = 0;

    void step(uint32_t rows, uint32_t offset, bool verifyHeader = false) {
        require(rows > 0 && rows <= maxPrompt && offset + rows <= maxContext);
        require(!verifyHeader || (offset == 0 && rows > draftTokens));
        usedContext = std::max(usedContext, offset + rows);
        auto cmd = [queue commandBuffer];
        auto e = [cmd computeCommandEncoder];
        require(cmd && e);
        bool residual = false;
        for (const Layer &l : layers) {
            // After layer 24, retain one single-token residual in a spare
            // normalization row. Prefill uses all rows and never takes this path.
            const bool checkpoint = rows == 1 && &l == &layers[24];
            normalize(e, l.norm, rows, checkpoint ? 2u : uint32_t(residual));
            linear(e, l.qkv, normalized, both, rows);
            bind(e, rope, {both, l.headNorm, trig, q, l.keys, l.values});
            [e setBytes:&offset length:4 atIndex:6];
            run(e, 8, 128, rows);
            bind(e, attention, {q, l.keys, l.values, attended});
            [e setBytes:&offset length:4 atIndex:4];
            run(e, 16, 128, rows);
            linear(e, l.output, attended, delta, rows);
            normalize(e, l.postNorm, rows, 1);
            linear(e, l.gateUp, normalized, both, rows);
            bind(e, gate, {both, gated});
            run(e, rows * 6, 128);
            linear(e, l.down, gated, delta, rows);
            residual = true;
        }
        normalize(e, finalNorm, rows, 1);
        if (verifyHeader) {
            bind(e, promptHead, {normalized, head.w, head.meta, logits});
            [e setBufferOffset:(rows - 1 - draftTokens) * hidden * sizeof(float) atIndex:0];
            Dims d{draftTokens + 1, hidden, classes, 0};
            [e setBytes:&d length:sizeof(d) atIndex:4];
            run(e, classes / 4, 128);
        } else {
            linear(e, head, normalized, logits, 1, rows - 1);
        }
        finish(cmd, e);
    }

    int prediction(uint32_t row = 0) const {
        require(row <= draftTokens);
        const float *p = (const float *)logits.contents + row * classes;
        float best;
        vDSP_Length index = 0;
        vDSP_maxvi(p, 1, &best, &index, classes);
        require(std::isfinite(best) && index < classes);
        return int(index);
    }

    // Compare two existing output rows without running a layer again. After
    // step(1, ...), x is the final residual and delta is the last MLP update.
    // Reusing the final RMS scale makes this an additive logit contribution.
    // No activation snapshot, extra Metal command or vocabulary scan.
    float earlierLead(int lower, int higher, bool checkpoint = false) const {
        const auto *residual = static_cast<const float *>(x.contents);
        const auto *update = static_cast<const float *>(delta.contents);
        const auto *saved = static_cast<const float *>(normalized.contents) + hidden;
        const auto *norm = static_cast<const float *>(finalNorm.contents);
        const auto *weights = static_cast<const uint8_t *>(head.w.contents);
        const auto *params = static_cast<const float *>(head.meta.contents);
        const auto *lo = weights + size_t(lower) * hidden;
        const auto *hi = weights + size_t(higher) * hidden;
        float energy = 0;
        vDSP_svesq(residual, 1, &energy, hidden);
        float sum = 0;
        for (uint32_t i = 0; i < hidden; ++i) {
            const float a = (lo[i] - params[2 * lower + 1]) * params[2 * lower];
            const float b = (hi[i] - params[2 * higher + 1]) * params[2 * higher];
            const float value = checkpoint ? saved[i] : residual[i] - update[i];
            sum += value * norm[i] * (a - b);
        }
        const float lead = sum / std::sqrt(energy / hidden + 1.e-6f);
        return std::isfinite(lead) ? lead : 0.f;
    }


    // Reuse the single logit buffer for both short-speech evidence and the
    // optional choice. The header and all existing cache entries stay intact.
    int textToken(const Audio &audio, const std::vector<int64_t> &prefix, int token,
                  CadenzaQwenObserve observe, CadenzaQwenSelect selectChoice, void *context) const {
        const uint32_t row = prefix.size() == draftTokens ? draftTokens : 0;
        constexpr size_t capacity = 16, block = 512;
        const bool opening = observe && selectChoice && prefix.size() == draftTokens;
        const size_t limit = opening ? capacity : 8;
        const float *scores = (const float *)logits.contents + row * classes;
        const float best = scores[token];
        const float maxGap = std::log(3.0f);
        if (!observe) {
            // Two contiguous maxima are cheaper than ranking every block.
            // Skip empty chunks at the first and last class.
            float other = -INFINITY, upper = -INFINITY;
            if (token > 0)
                vDSP_maxv(scores, 1, &other, token);
            const size_t start = size_t(token) + 1;
            if (start < classes)
                vDSP_maxv(scores + start, 1, &upper, classes - start);
            const float next = std::max(other, upper);
            // Allow a wider check only if the existing runner-up is a comma.
            const bool pause = audio.comma >= 0 && audio.comma < classes &&
                               scores[audio.comma] == next && best - next <= std::log(8.f);
            if (!selectChoice || (best - next > maxGap && !pause))
                return token;
        }
        std::array<int, capacity> ids{token};
        size_t size = 1;
        float cutoff = best - 7.0f;
        for (size_t begin = 0; begin < classes; begin += block) {
            const size_t n = std::min<size_t>(block, classes - begin);
            float peak;
            vDSP_maxv(scores + begin, 1, &peak, n);
            if (peak < cutoff)
                continue;
            for (size_t i = begin; i < begin + n; ++i) {
                if (!(scores[i] >= cutoff) || int(i) == token)
                    continue;
                size_t j = size;
                while (j > 1 && scores[i] > scores[ids[j - 1]]) {
                    if (j < limit)
                        ids[j] = ids[j - 1];
                    --j;
                }
                if (j == limit)
                    continue;
                ids[j] = int(i);
                if (size < limit)
                    ++size;
                if (size == limit)
                    cutoff = scores[ids[limit - 1]];
            }
        }
        // Most positions have a clear winner. Avoid even decoding strings
        // when there is no observer and the second token cannot qualify.
        const bool close = selectChoice && size >= 2 && best - scores[ids[1]] <= maxGap;
        const bool pause = !observe && selectChoice && size >= 2 && ids[1] == audio.comma &&
                           best - scores[ids[1]] <= std::log(8.f);
        if (!observe && !close && !pause)
            return token;
        std::array<std::string, capacity> words;
        std::array<CadenzaQwenChoice, capacity> choices;
        for (size_t j = 0; j < size; ++j) {
            if (ids[j] != audio.end)
                words[j] = audio.tokenizer->Decode({ids[j]});
            const auto &word = words[j];
            choices[j] = {word.find('\0') == std::string::npos ? word.c_str() : nullptr, best - scores[ids[j]], 0.f, 0.f};
        }
        // Short Mandarin clips already collect these spellings. Only consider
        // the second token outside the normal window if the existing row can
        // support a mixed-case Latin name. No extra logit scan or decoder step.
        const bool spelling = observe && selectChoice && size >= 5 &&
            words[0].size() == 3 && words[1].size() >= 4 && words[1].size() <= 24 &&
            ((words[1][0] >= 'A' && words[1][0] <= 'Z') || (words[1][0] >= 'a' && words[1][0] <= 'z')) &&
            choices[1].gap <= std::log(16.0f);
        const bool split = observe && selectChoice && size >= 4 && !close &&
            words[0].size() == 3 && words[1].size() == 6 && words[2].size() == 3 &&
            choices[2].gap <= std::log(16.f) && choices[2].gap - choices[1].gap <= std::log(2.f);
        const bool onset = opening && size >= 5 && words[0].size() == 3 &&
            words[1].size() == 3 && words[2].size() == 6 && choices[2].gap <= std::log(64.f);
        if ((opening ? onset : (close || spelling || pause || split)) && ids[1] != audio.end) {
            // Only the one-row text step still has its last residual in row 0.
            if (prefix.size() > draftTokens && words[0].size() == 3) {
                if (split)
                    choices[2].earlierLead = earlierLead(ids[2], ids[1]);
                else if (pause || (observe && size >= 5 && words[1].size() == 3 &&
                                   choices[1].gap <= std::log(2.f)))
                    choices[1].earlierLead = earlierLead(ids[1], token);
            }
            const auto previous = prefix.size() > draftTokens ? audio.tokenizer->Decode({prefix.back()}) : std::string{};
            const bool phrase = !opening && close && size >= 5 && previous.size() == 3 &&
                words[0].size() == 6 && words[1].size() == 3 && choices[1].gap <= std::log(2.f);
            if (phrase) {
                for (size_t i = 2; i < size; ++i)
                    if (words[i].size() == 6 && choices[i].gap <= std::log(512.f))
                        choices[i].contextLead = earlierLead(ids[i], token, true);
            }
            std::string contextText;
            if (previous == "，" && size >= 4 && words[0].size() == 3 &&
                words[1].size() == 6 && choices[1].gap <= std::log(1.1f)) {
                choices[1].earlierLead = earlierLead(ids[1], token);
                contextText = audio.tokenizer->Decode(std::vector<int64_t>(prefix.begin() + draftTokens, prefix.end()));
            }
            if (previous.find('\0') == std::string::npos && contextText.find('\0') == std::string::npos) {
                const int chosen = selectChoice(context, int32_t(prefix.size() - draftTokens),
                                                previous.c_str(), contextText.c_str(), choices.data(), int32_t(size));
                if (chosen > 0 && size_t(chosen) < size && (chosen <= 2 || phrase) && ids[chosen] != audio.end &&
                    choices[chosen].text && !words[chosen].empty() &&
                    (choices[chosen].gap <= maxGap || ((spelling || pause) && chosen == 1) ||
                     ((split || onset) && chosen == 2) ||
                     (phrase && chosen >= 2 && choices[chosen].contextLead >= std::log(8.f) &&
                      choices[chosen].gap <= std::log(256.f))))
                    return ids[chosen];
            }
        }
        if (observe)
            observe(context, choices.data(), int32_t(std::min<size_t>(8, size)));
        return token;
    }

    // No previous utterance is required to recognize the next one. Wipe
    // the working buffers on success, failure and cancellation, keeping weights.
    void clearSpeech() {
        for (Buffer b : {mel, f1, f2, x, delta, normalized, both, q, attended, gated, logits})
            memset(b.contents, 0, b.length);
        if (usedContext)
            for (const auto &layer : layers) {
                memset(layer.keys.contents, 0, usedContext * hidden * 4);
                memset(layer.values.contents, 0, usedContext * hidden * 4);
            }
        usedContext = 0;
    }

    static bool looping(const std::vector<int64_t> &ids) {
        // A single repeated word is often intentional. Reject only a sustained
        // exact token cycle and let the original recognizer try the entire clip.
        if (ids.size() < 64)
            return false;
        for (int period = 1; period <= 8; ++period)
            if (std::equal(ids.end() - 64, ids.end() - period, ids.end() - 64 + period))
                return true;
        return false;
    }

    struct Start {
        uint32_t count;
        int token;
        std::vector<int64_t> ids;
    };

    std::optional<Start> prefill(const Audio &audio, const std::vector<float> &front, AudioPass pass,
                                 const std::vector<int64_t> &draft, CadenzaQwenStop stop, void *contextPtr) {
        auto features = encode(front, pass);
        if (stop && stop(contextPtr))
            return std::nullopt;
        require(!features.empty());
        const size_t n = features.size() / hidden;
        const size_t context = audio.head.size() + n + audio.tail.size();
        require(n * hidden == features.size() && context <= maxPrompt && context + maxTokens <= maxContext);
        uint32_t count = 0;
        for (auto id : audio.head)
            embed(id, count++);
        memcpy((float *)x.contents + count * hidden, features.data(), features.size() * 4);
        count += n;
        for (auto id : audio.tail)
            embed(id, count++);
        const bool verify = draft.size() == draftTokens && count + draftTokens <= maxPrompt &&
                            std::all_of(draft.begin(), draft.end(), [&](int64_t id) {
                                return id >= 0 && id < classes && id != audio.end;
                            });
        if (verify)
            for (uint32_t i = 0; i < draftTokens; ++i)
                embed(draft[i], count + i);
        step(count + (verify ? draftTokens : 0), 0, verify);
        if (stop && stop(contextPtr))
            return std::nullopt;
        int token = prediction();
        std::vector<int64_t> ids;
        // Causal attention cannot see the unverified suffix. On disagreement
        // resume at the first rejected position, overwriting those KV entries.
        // usedContext still covers the full draft for the end-of-call wipe.
        if (verify)
            for (uint32_t i = 0; i < draftTokens && token == draft[i]; ++i) {
                ids.push_back(token);
                ++count;
                token = prediction(i + 1);
            }
        return Start{count, token, std::move(ids)};
    }

    std::optional<std::string> generate(const Audio &audio, const std::vector<float> &front, bool calibrate,
                                        CadenzaQwenStop stop, void *contextPtr, CadenzaQwenObserve observe,
                                        CadenzaQwenSelect selectChoice) {
        if (front.empty())
            return std::string{};
        const bool adjust = calibrate && front.size() <= audioWindow * 896 &&
                            audio.draftHeader.size() == draftTokens;
        auto pass = adjust ? AudioPass::calibrated : AudioPass::standard;
        auto start = prefill(audio, front, pass, audio.draftHeader, stop, contextPtr);
        // The adjustment was validated for Mandarin only. A different automatic
        // header resumes at the first changed layer, before decoding any text.
        // Its suggested language is verified again at standard precision.
        if (adjust && start && start->ids.size() != draftTokens) {
            auto nextDraft = audio.draftHeader;
            if (start->ids.size() == 1)
                nextDraft[1] = start->token;
            start = prefill(audio, front, AudioPass::resume, nextDraft, stop, contextPtr);
        }
        if (!start)
            return std::nullopt;
        auto &[count, token, ids] = *start;
        // A locale preference alone cannot qualify a clip. A different language
        // accepted on the resume pass may also have exactly three header tokens.
        if (ids.size() != draftTokens || ids != audio.draftHeader) {
            observe = nullptr;
            selectChoice = nullptr;
        }
        // Leave the decoder and its KV cache on the original path. A
        // suggested hesitation removal cannot influence any later token.
        std::optional<size_t> pendingPause;
        bool confirmedPause = false;
        while (token != audio.end && ids.size() < maxTokens)
            @autoreleasepool {
                if (observe && ids.size() - draftTokens > 32)
                    observe = nullptr;
                if (selectChoice && ids.size() - draftTokens >= 64)
                    selectChoice = nullptr;
                if (observe || (selectChoice && ids.size() > draftTokens)) {
                    try {
                        const auto choose = selectChoice;
                        const int next = textToken(audio, ids, token, observe, choose, contextPtr);
                        if (next != token && next == audio.comma && !observe) {
                            if (!pendingPause)
                                pendingPause = ids.size();
                        } else if (next != token) {
                            pendingPause.reset();
                            // At most one adjustment. Existing short-speech
                            // evidence described the unmodified greedy path.
                            if (observe)
                                observe(contextPtr, nullptr, 0);
                            observe = nullptr;
                            selectChoice = nullptr;
                            token = next;
                        }
                    } catch (const std::exception &) {
                        // Optional evidence must never discard a valid decode.
                        if (observe)
                            observe(contextPtr, nullptr, 0);
                        observe = nullptr;
                        selectChoice = nullptr;
                    }
                }
                ids.push_back(token);
                require(!looping(ids));
                embed(token, 0);
                step(1, count++);
                if (stop && stop(contextPtr))
                    return std::nullopt;
                token = prediction();
                if (pendingPause && ids.size() == *pendingPause + 1 && token == audio.comma) {
                    const auto *scores = static_cast<const float *>(logits.contents);
                    float left = -INFINITY, right = -INFINITY;
                    if (token > 0)
                        vDSP_maxv(scores, 1, &left, token);
                    if (size_t(token) + 1 < classes)
                        vDSP_maxv(scores + token + 1, 1, &right, classes - token - 1);
                    confirmedPause = scores[token] - std::max(left, right) >= std::log(64.f);
                }
            }
        require(token == audio.end);
        if (ids.empty())
            return std::string{};
        if (confirmedPause && pendingPause && *pendingPause > draftTokens &&
            *pendingPause + 2 < ids.size() && ids[*pendingPause + 1] == audio.comma)
            ids.erase(ids.begin() + *pendingPause);
        auto end = ids.begin() + std::min<size_t>(16, ids.size());
        auto it = std::find(ids.begin(), end, audio.delimiter);
        require(it != end);
        ids.erase(ids.begin(), it + 1);
        // An EOS immediately following the language header is a valid
        // no-speech result. Do not permanently demote this model to the CPU.
        if (ids.empty())
            return std::string{};
        std::string result = audio.tokenizer->Decode(ids);
        require(!result.empty() && result.find("\xef\xbf\xbd") == std::string::npos &&
                result.find("<|") == std::string::npos && result.find("<asr_text>") == std::string::npos &&
                result.find(char(0)) == std::string::npos);
        return result;
    }
};
} // namespace cq

struct CadenzaQwen {
    cq::Audio audio;
    cq::Decoder decoder;
};

CadenzaQwen *CadenzaQwenCreate(const char *modelDirectory, const char *shaderFile, int32_t threads) {
    @autoreleasepool {
        try {
            if (!modelDirectory || !shaderFile)
                return nullptr;
            auto m = std::make_unique<CadenzaQwen>();
            NSString *dir = [NSString stringWithUTF8String:modelDirectory];
            if (!dir)
                return nullptr;
            // The decoder file has no dependency on shader compilation or
            // the audio tower. Verify it once in parallel, then join before
            // touching any of its tensors. If a worker cannot be scheduled,
            // std::async may defer the same work to the calling thread.
            auto pending = std::async(std::launch::async | std::launch::deferred, [dir] {
                @autoreleasepool {
                    return std::make_unique<cq::Weights>(
                        [dir stringByAppendingPathComponent:@"decoder.int8.onnx"], cq::Weights::Part::decoder);
                }
            });
            m->audio.open(dir, threads);
            m->decoder.open(dir, [NSString stringWithUTF8String:shaderFile], pending);
            return m.release();
        } catch (const std::exception &) {
            return nullptr;
        }
    }
}

void CadenzaQwenDestroy(CadenzaQwen *m) {
    delete m;
}

char *CadenzaQwenDecode(CadenzaQwen *m, const float *pcm, int32_t count, bool calibrate,
                        CadenzaQwenStop stop, void *context, CadenzaQwenObserve observe,
                        CadenzaQwenSelect selectChoice) {
    @autoreleasepool {
        if (!m || !pcm || count <= 0 || count > 400000 || (stop && stop(context)))
            return nullptr;
        if (!std::all_of(pcm, pcm + count, [](float n) { return std::isfinite(n); }))
            return nullptr;

        if (count < 1600)
            return strdup("");
        struct Discard {
            cq::Decoder &decoder;

            ~Discard() {
                decoder.clearSpeech();
            }
        } cleanup{m->decoder};

        try {
            auto mel = m->audio.features(pcm, count);
            if (mel.empty() || (stop && stop(context)))
                return nullptr;
            auto front = m->decoder.convolve(mel);
            if (stop && stop(context))
                return nullptr;
            auto text = m->decoder.generate(m->audio, front, calibrate, stop, context,
                                            count < 64000 ? observe : nullptr, selectChoice);
            return text ? strdup(text->c_str()) : nullptr;
        } catch (const std::exception &) {
            return nullptr;
        }
    }
}
