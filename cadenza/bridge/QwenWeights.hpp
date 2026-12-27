#pragma once
// The accelerator accepts one pinned ONNX export. Decode tensor initializers
// in memory without writing a second copy of a user's model to disk.
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>
#include <stdexcept>
#include <unordered_map>
#include <cmath>
#include <algorithm>
#include <CommonCrypto/CommonDigest.h>
#import <Foundation/Foundation.h>

namespace cq {
inline void require(bool valid) {
    if (!valid)
        throw std::runtime_error("Unsupported Qwen resource");
}

inline NSData *verified(NSString *path, NSUInteger expectedSize, const char *digest) {
    NSNumber *size = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil][NSFileSize];
    require(size && size.unsignedLongLongValue == expectedSize && strlen(digest) == 64);
    NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
    require(data && data.length == expectedSize && data.length <= UINT32_MAX);
    uint8_t hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, static_cast<CC_LONG>(data.length), hash);
    const char hex[] = "0123456789abcdef";
    for (size_t i = 0; i < sizeof(hash); ++i)
        require(digest[2 * i] == hex[hash[i] >> 4] && digest[2 * i + 1] == hex[hash[i] & 15]);
    return data;
}

// Bounded reader for the fields used by this export. It is never used on
// an unknown model. Shapes, types and element counts are checked again below.
struct Bytes {
    const uint8_t *p = nullptr;
    size_t size = 0;

    Bytes take(size_t n) {
        require(n <= size);
        Bytes result{p, n};
        p += n;
        size -= n;
        return result;
    }

    uint64_t number() {
        uint64_t v = 0;
        for (unsigned shift = 0; shift < 64; shift += 7) {
            auto b = *take(1).p;
            v |= uint64_t(b & 127) << shift;
            if (b < 128)
                return v;
        }
        throw std::runtime_error("Invalid varint");
    }

    template <class F> void fields(F visit) const {
        Bytes b = *this;
        while (b.size) {
            const auto tag = b.number();
            const auto key = tag >> 3;
            switch (tag & 7) {
            case 0:
                visit(key, Bytes{}, b.number());
                break;
            case 1:
                b.take(8);
                break;
            case 2: {
                const auto n = b.number();
                visit(key, b.take(n), 0);
                break;
            }
            case 5:
                b.take(4);
                break;
            default:
                throw std::runtime_error("Unsupported field");
            }
        }
    }
};

struct Tensor {
    std::vector<size_t> shape;
    uint64_t kind = 0;
    Bytes bytes;

    const uint8_t *raw(size_t rows, size_t columns) const {
        require((kind == 2 || kind == 3) && shape == std::vector<size_t>({rows, columns}) &&
                bytes.size == rows * columns);
        return bytes.p;
    }

    void floats(float *dst, size_t n) const {
        require(kind == 1 && bytes.size == n * sizeof(float));
        memcpy(dst, bytes.p, bytes.size);
        for (size_t i = 0; i < n; ++i)
            require(std::isfinite(dst[i]));
    }

    void zeroPoints(float *dst, size_t n) const {
        // The encoder is signed, symmetric int8. Its packed weights are
        // shifted into the same unsigned representation as decoder weights.
        require(kind == 2 || kind == 3);
        Bytes b = bytes;
        for (size_t i = 0; i < n; ++i) {
            const auto z = b.number();
            require(z < 256 && (kind == 2 || z == 0));
            dst[i] = kind == 3 ? 128.f : float(z);
        }
        require(!b.size);
    }
};

struct Weights {
    std::unordered_map<std::string, Tensor> tensors;
    NSData *data; // Retains the mapped bytes referenced by the tensor views.
    Bytes positional;
    enum class Part { convolution, encoder, decoder };

    explicit Weights(NSString *file, Part part) {
        if (part == Part::convolution)
            data =
                verified(file, 44148281, "d22dc4423e0940e49884e903d2ea2f7e5567c14fc1aed97e4e26d6b8f208ef9e");
        else if (part == Part::encoder)
            data =
                verified(file, 182491662, "60748d3e6744a57c9c91e1b17424a6c2990567e8adceb0783940c03ed98fa9d9");
        else
            data =
                verified(file, 755914231, "4f6885be5959ae26af3089d38ee7972c5fafbeeb1cf8d5e76eab6d8b61ca5771");
        Bytes{static_cast<const uint8_t *>(data.bytes), data.length}.fields(
            [this](auto field, Bytes graph, auto) {
                if (field != 7)
                    return;
                graph.fields([this](auto tag, Bytes msg, auto) {
                    // The position table is a Constant node, not a graph initializer.
                    if (tag == 1 && msg.size >= 1500 * 896 * sizeof(float)) {
                        msg.fields([&](auto key, Bytes attr, auto) {
                            if (key == 5)
                                attr.fields([&](auto f, Bytes tensor, auto) {
                                    if (f == 5)
                                        tensor.fields([&](auto g, Bytes b, auto) {
                                            if (g == 9 && b.size == 1500 * 896 * 4)
                                                positional = b;
                                        });
                                });
                        });
                    }
                    if (tag != 5)
                        return;
                    std::string name;
                    Tensor t;
                    msg.fields([&](auto key, Bytes b, auto value) {
                        switch (key) {
                        case 1:
                            t.shape.push_back(value);
                            break;
                        case 2:
                            t.kind = value;
                            break;
                        case 8:
                            name.assign(reinterpret_cast<const char *>(b.p), b.size);
                            break;
                        case 4:
                        case 5:
                        case 9:
                            t.bytes = b;
                            break;
                        }
                    });
                    require(!name.empty() && tensors.emplace(name, std::move(t)).second);
                });
            });
    }

    const Tensor &operator[](const std::string &name) const {
        return tensors.at(name);
    }
};
} // namespace cq
