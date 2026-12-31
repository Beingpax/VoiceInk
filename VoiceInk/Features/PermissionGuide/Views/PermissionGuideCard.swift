import SwiftUI

/// One step at a time, in a small card that points at the control.
struct PermissionGuideCard: View {
    struct Model: Equatable {
        var instruction: PermissionGuideInstruction
        var pointer: PermissionGuidePointer?
        var isShowingReason = false
    }

    let model: Model
    var onToggleReason: () -> Void = {}
    let onClose: () -> Void

    private static let width: CGFloat = 256

    private var instruction: PermissionGuideInstruction { model.instruction }

    var body: some View {
        Group {
            if instruction.step == .done {
                done
            } else {
                step
            }
        }
        .padding(pointerEdge, model.pointer == nil ? 0 : PermissionGuidePointer.length)
        .floatingCardSurface(in: PermissionGuideCardShape(pointer: model.pointer))
    }

    private var step: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    if let number = instruction.step.number {
                        Text("Step \(number) of \(PermissionGuideStep.count)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.Text.secondary)
                    }
                    title
                }
                Spacer(minLength: 0)
                GlassIconButton(systemImage: "xmark", help: "Close", size: 20, action: onClose)
            }

            if let illustration = instruction.illustration {
                PermissionGuideIllustration(illustration: illustration)
            }

            if let detail = instruction.detail {
                Text(verbatim: detail)
                    .font(.callout)
                    .foregroundStyle(AppTheme.Text.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let reason = instruction.reason {
                reasonButton
                if model.isShowingReason {
                    PermissionReasonDetails(reason: reason)
                }
            }
        }
        .padding(16)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var reasonButton: some View {
        Button(action: onToggleReason) {
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                Text("Why is this needed?")
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .foregroundStyle(AppTheme.Text.secondary)
                    .rotationEffect(.degrees(model.isShowingReason ? 90 : 0))
                    .accessibilityHidden(true)
            }
            .font(.callout.weight(.semibold))
            .foregroundStyle(AppTheme.Text.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var done: some View {
        HStack(spacing: 10) {
            OnboardingDoneMark(size: 24)
            title
        }
        .padding(16)
        .fixedSize()
    }

    private var title: some View {
        Text(verbatim: instruction.title)
            .font(.title3.weight(.semibold))
            .foregroundStyle(AppTheme.Text.primary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var pointerEdge: Edge.Set {
        model.pointer?.side == .left ? .leading : .trailing
    }
}

/// A rounded card with a small arrow on one side.
private struct PermissionGuideCardShape: Shape {
    let pointer: PermissionGuidePointer?

    func path(in rect: CGRect) -> Path {
        guard let pointer else { return card(in: rect) }

        let length = PermissionGuidePointer.length
        let isOnLeft = pointer.side == .left
        let body = CGRect(
            x: rect.minX + (isOnLeft ? length : 0), y: rect.minY, width: rect.width - length, height: rect.height)
        let tip = CGPoint(x: isOnLeft ? rect.minX : rect.maxX, y: rect.minY + pointer.y)
        // One point inside the card, so the two shapes join.
        let base = isOnLeft ? body.minX + 1 : body.maxX - 1

        var arrow = Path()
        arrow.move(to: tip)
        arrow.addLine(to: CGPoint(x: base, y: tip.y - PermissionGuidePointer.height / 2))
        arrow.addLine(to: CGPoint(x: base, y: tip.y + PermissionGuidePointer.height / 2))
        arrow.closeSubpath()
        return card(in: body).union(arrow)
    }

    private func card(in rect: CGRect) -> Path {
        Path(roundedRect: rect, cornerRadius: AppTheme.Radius.xlarge, style: .continuous)
    }
}

#Preview("Add") {
    PermissionGuideCard(model: .init(instruction: .init(step: .clickAddButton, pane: .accessibility)), onClose: {})
        .padding(40)
}

#Preview("Override") {
    PermissionGuideCard(
        model: .init(
            instruction: .init(step: .overrideProtections, pane: .accessibility), pointer: .init(side: .right, y: 60)),
        onClose: {}
    )
    .padding(40)
}

#Preview("Review") {
    PermissionGuideCard(
        model: .init(
            instruction: .init(step: .confirmItems, pane: .accessibility), pointer: .init(side: .left, y: 120)),
        onClose: {}
    )
    .padding(40)
}

#Preview("Why") {
    PermissionGuideCard(
        model: .init(
            instruction: .init(step: .confirmItems, pane: .accessibility), pointer: .init(side: .left, y: 120),
            isShowingReason: true),
        onClose: {}
    )
    .padding(40)
}

#Preview("Done") {
    PermissionGuideCard(model: .init(instruction: .init(step: .done, pane: .accessibility)), onClose: {})
        .padding(40)
}
