import SwiftUI

struct PlushSkinPicker: View {
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 6) {
            ForEach(PlushSkin.allCases, id: \.self) { skin in
                tile(for: skin)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func tile(for skin: PlushSkin) -> some View {
        let selected = PlushTheme.shared.skin == skin
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        return Button {
            PlushTheme.shared.select(skin)
        } label: {
            VStack(spacing: 4) {
                Group {
                    if let sample = Self.samples[skin] {
                        Image(decorative: sample, scale: 3)
                    } else {
                        Image(systemName: "waveform").font(.title).foregroundStyle(skin.accent)
                    }
                }
                .frame(width: 47, height: 57)
                .accessibilityHidden(true)

                Text(verbatim: skin.title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .frame(minHeight: 17)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 8)
            .frame(minWidth: 0, maxWidth: .infinity)
            .background {
                shape.fill(skin.swatch.gradient)
                    .overlay {
                        if selected {
                            shape.fill(skin.accent.opacity(0.14))
                        }
                    }
                    .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
            }
            .overlay {
                if contrast == .increased {
                    shape.strokeBorder(Color.primary.opacity(selected ? 1 : 0.4), lineWidth: selected ? 2 : 1)
                }
            }
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .bold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, skin.selection)
                        .padding(5)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: skin.title))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // These swatches never animate. Composite the seven stitches and microphone
    // once at 3x so the form only lays out one image per skin. The live meter below
    // the picker continues to use the real recording layers.
    static let samples: [PlushSkin: CGImage] = {
        var result: [PlushSkin: CGImage] = [:]
        let heights: [CGFloat] = [8, 14, 11, 20, 16, 10, 7]
        for skin in PlushSkin.allCases {
            let textures = PlushWaveform.textures(for: skin)
            guard textures.count == 3,
                  let mic = SettingsArtwork.microphone.image(for: skin, compact: true)?
                    .cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let ctx = CGContext(data: nil, width: 141, height: 171, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.interpolationQuality = .high
            ctx.scaleBy(x: 3, y: 3)
            let width = 33 * CGFloat(mic.width) / CGFloat(mic.height)
            ctx.draw(mic, in: CGRect(x: (47 - width) / 2, y: 24, width: width, height: 33))
            for (index, height) in heights.enumerated() {
                let rect = CGRect(x: CGFloat(index * 7), y: (20 - height) / 2, width: 5, height: height)
                ctx.saveGState()
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
                ctx.clip()
                ctx.draw(textures[skin.yarn(at: abs(index - 3))], in: rect)
                ctx.restoreGState()
            }
            result[skin] = ctx.makeImage()
        }
        return result
    }()
}
