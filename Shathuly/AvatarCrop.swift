import SwiftUI
import UIKit

/// صورةٌ تنتظر الضبط.
struct Croppable: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// قصُّ الصورة الشخصيّة قبل رفعها — كـ`AvatarCrop.kt`: تُحرَّك بإصبعٍ وتُكبَّر بإصبعين داخل الدائرة.
struct AvatarCrop: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let image: UIImage
    let done: (Data) -> Void
    @State private var control = CropControl()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("اضبط صورتك").font(.display(size: 16)).foregroundColor(p.b800)
            Text("حرّك الصورة بإصبعك، وكبّرها بإصبعين، حتى يستوي وجهك في الدائرة.")
                .font(.app(size: 13)).foregroundColor(p.b600).lineSpacing(4).padding(.top, 4)
            CropArea(image: image, control: control)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 340)
                .overlay(
                    ZStack {
                        Color.black.opacity(0.47)
                        Circle().blendMode(.destinationOut)
                    }
                    .compositingGroup().allowsHitTesting(false)
                )
                .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 1).allowsHitTesting(false))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: .infinity)
                .padding(.top, 16)
                .accessibilityLabel("صورتك — حرّكها وكبّرها")
            HStack(spacing: 8) {
                SolidButton(label: "إلغاء", main: false, size: 14, height: 44, wide: true) { dismiss() }
                SolidButton(label: "اعتمد الصورة", size: 14, height: 44, wide: true) {
                    if let d = control.cut(image, side: 800) { done(d) } else { Toast.show("تعذّر قصُّ الصورة") }
                    dismiss()
                }
            }
            .padding(.top, 20)
            Spacer(minLength: 0)
        }
        .padding(20).padding(.top, 8)
        .background(p.surface.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled()
    }
}

final class CropControl {
    fileprivate weak var view: CropScroll?

    /// ما في المربّع الظاهر — بطولِ ضلعٍ واحد.
    func cut(_ image: UIImage, side: CGFloat) -> Data? {
        guard let v = view, v.bounds.width > 0, v.zoomScale > 0 else { return nil }
        let k = side / v.bounds.width
        let size = CGSize(width: image.size.width * v.zoomScale * k, height: image.size.height * v.zoomScale * k)
        let at = CGPoint(x: -v.contentOffset.x * k, y: -v.contentOffset.y * k)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: fmt).image { c in
            UIColor.white.setFill()
            c.fill(CGRect(x: 0, y: 0, width: side, height: side))
            image.draw(in: CGRect(origin: at, size: size))
        }
        .jpegData(compressionQuality: 0.88)
    }
}

private struct CropArea: UIViewRepresentable {
    let image: UIImage
    let control: CropControl

    func makeUIView(context: Context) -> CropScroll {
        let v = CropScroll(image)
        control.view = v
        return v
    }

    func updateUIView(_ v: CropScroll, context: Context) {}
}

/// صورةٌ في مربّع: أصغرُ تكبيرٍ يملؤه، وأكبرُه ستّةُ أضعافه، ولا يبقى في جوانبه فراغ.
final class CropScroll: UIScrollView, UIScrollViewDelegate {
    private let pic: UIImageView
    private var fitted: CGFloat = 0

    init(_ image: UIImage) {
        pic = UIImageView(image: image)
        super.init(frame: .zero)
        /* المواضعُ من اليسار — فالقصُّ يُحسب بها */
        semanticContentAttribute = .forceLeftToRight
        pic.frame = CGRect(origin: .zero, size: image.size)
        addSubview(pic)
        delegate = self
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let s = bounds.width, w = pic.image?.size.width ?? 0, h = pic.image?.size.height ?? 0
        guard s > 0, w > 0, h > 0, s != fitted else { return }
        fitted = s
        let least = max(s / w, s / h)
        minimumZoomScale = least
        maximumZoomScale = least * 6
        zoomScale = least
        contentSize = CGSize(width: w * least, height: h * least)
        contentOffset = CGPoint(x: (w * least - s) / 2, y: (h * least - s) / 2)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { pic }
}
