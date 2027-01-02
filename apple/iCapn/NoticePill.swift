import UIKit

/// A status from the page (its toast, there), as iOS shows one for a moment: a pill that rises in
/// above the toolbar (as Mail's Undo Send; at the top it covered the rig menu and Connect), over
/// everything (the panel's sheet too), with its button (Undo) if it has one. A swipe down puts it
/// away; the page says when its time's up (EditorViewController).
final class NoticePill: UIView {
    let id: Int
    private let text: String
    private let act: () -> Void
    private let closed: () -> Void
    private let label = UILabel()
    private var buttonWidth: CGFloat = 0
    private var gone = false

    init(id: Int, text: String, action: String, act: @escaping () -> Void, closed: @escaping () -> Void) {
        self.id = id
        self.text = text
        self.act = act
        self.closed = closed
        super.init(frame: .zero)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 4)

        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        blur.translatesAutoresizingMaskIntoConstraints = false
        blur.layer.cornerRadius = 22
        blur.layer.cornerCurve = .continuous
        blur.clipsToBounds = true
        addSubview(blur)

        label.text = text
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.textColor = .label
        // Its whole line while it fits (nothing else says how wide the pill is: squeezed, it broke
        // words and ran out of lines), wrapped at words where it doesn't (`show`: the room there is).
        label.setContentCompressionResistancePriority(.required - 1, for: .horizontal)
        label.setContentHuggingPriority(.required - 1, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [label])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        if !action.isEmpty {
            var config = UIButton.Configuration.plain()
            config.title = action
            config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in
                var a = a
                a.font = .preferredFont(forTextStyle: .subheadline).withTraits(.traitBold)
                return a
            }
            let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
                guard let self, !self.gone else { return }
                self.act()
                self.hide()
            })
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            row.addArrangedSubview(button)
            buttonWidth = button.intrinsicContentSize.width + row.spacing
        }
        blur.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            blur.topAnchor.constraint(equalTo: topAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor),
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: blur.contentView.topAnchor, constant: 11),
            row.bottomAnchor.constraint(equalTo: blur.contentView.bottomAnchor, constant: -11),
            row.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor, constant: 20),
            row.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor, constant: action.isEmpty ? -20 : -12),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped))
        swipe.direction = .down
        addGestureRecognizer(swipe)
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { fatalError() }

    /// `above`: the room the bars take at the window's bottom (the toolbar, or the safe area's).
    func show(in window: UIWindow, above: CGFloat) {
        translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(self)
        // The text's room: the pill's widest (the window less 16 each side, at most 560) less its
        // insets and the button, so a long one wraps at words within it.
        let widest = min(window.bounds.width - 32, 560)
        label.preferredMaxLayoutWidth = max(80, widest - 20 - (buttonWidth > 0 ? 12 + buttonWidth : 20))
        NSLayoutConstraint.activate([
            label.widthAnchor.constraint(lessThanOrEqualToConstant: label.preferredMaxLayoutWidth),
            bottomAnchor.constraint(equalTo: window.bottomAnchor, constant: -(above + 8)),
            centerXAnchor.constraint(equalTo: window.centerXAnchor),
            widthAnchor.constraint(lessThanOrEqualTo: window.widthAnchor, constant: -32),
            widthAnchor.constraint(lessThanOrEqualToConstant: 560),
        ])
        window.layoutIfNeeded()
        alpha = 0
        transform = CGAffineTransform(translationX: 0, y: bounds.height + above + 20)
        UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0) {
            self.alpha = 1
            self.transform = .identity
        }
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    func hide() {
        guard !gone else { return }
        gone = true
        UIView.animate(withDuration: 0.25, animations: {
            self.alpha = 0
            self.transform = CGAffineTransform(translationX: 0, y: self.bounds.height + 40)
        }, completion: { _ in self.removeFromSuperview() })
    }

    @objc private func swiped() {
        guard !gone else { return }
        closed()
        hide()
    }
}

private extension UIFont {
    func withTraits(_ traits: UIFontDescriptor.SymbolicTraits) -> UIFont {
        guard let d = fontDescriptor.withSymbolicTraits(traits) else { return self }
        return UIFont(descriptor: d, size: 0)
    }
}
