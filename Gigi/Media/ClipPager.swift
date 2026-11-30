import SwiftUI

/// Keeps adjacent pages mounted so their posters and first video frames can load before a swipe.
struct ClipPager<Page: View>: View {
    let works: [Work]
    private let indices: [String: Int]
    let close: () -> Void
    @ViewBuilder let page: (Work, Bool, EdgeInsets, @escaping (Int) -> Void) -> Page

    @State private var currentID: String
    @State private var position = 0
    @State private var offset: CGFloat = 0
    @State private var settling = false
    @State private var layoutRevision = 0
    @State private var vertical: Bool?
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(works: [Work], initialID: String, close: @escaping () -> Void,
         @ViewBuilder page: @escaping (Work, Bool, EdgeInsets, @escaping (Int) -> Void) -> Page) {
        self.works = works
        indices = Dictionary(uniqueKeysWithValues: works.enumerated().map { index, work in (work.id, index) })
        self.close = close
        self.page = page
        _currentID = State(initialValue: initialID)
    }

    var body: some View {
        GeometryReader { safe in
            GeometryReader { screen in
                let height = screen.size.height
                ZStack {
                    if let index = indices[currentID] ?? works.indices.first {
                        ForEach(positions, id: \.self) { slot in
                            let step = slot - position
                            let work = works[(index + step + works.count) % works.count]
                            page(work, step == 0, safe.safeAreaInsets) { turn($0, height: height) }
                                .id(work.id)
                                .frame(width: screen.size.width, height: height)
                                .clipped()
                                .accessibilityHidden(step != 0)
                                .allowsHitTesting(step == 0 && !settling)
                                .offset(y: CGFloat(step) * height + offset)
                        }
                    } else {
                        VStack {
                            SharedRecovery(message: "This clip is unavailable.")
                            Button("Back", action: close)
                        }
                    }
                }
                .frame(width: screen.size.width, height: height)
                .clipped()
                .contentShape(Rectangle())
                .simultaneousGesture(drag(height: height))
                .onChange(of: indices) { _, remaining in
                    resetMotion()
                    if remaining[currentID] == nil, let next = works.first {
                        currentID = next.id
                    }
                }
                .onChange(of: height) { resetMotion() }
                .onChange(of: touching) { _, down in
                    if !down {
                        vertical = nil
                        if !settling && offset != 0 { turn(0, height: height) }
                    }
                }
            }
            .ignoresSafeArea(.container)
        }
    }

    private var positions: [Int] {
        works.count > 1 ? [position - 1, position, position + 1] : [position]
    }

    private func drag(height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                guard !settling, works.count > 1 else { return }
                let dy = value.translation.height
                if vertical == nil { vertical = abs(dy) > abs(value.translation.width) }
                if vertical == true { offset = min(height, max(-height, dy)) }
            }
            .onEnded { value in
                guard vertical == true, !settling, height > 0 else { return }
                let dy = value.translation.height
                let projected = value.predictedEndTranslation.height
                let flick = abs(dy) > 24 && dy * projected > 0 && abs(projected) > height * 0.34
                let commit = abs(dy) > height * 0.28 || flick
                turn(commit ? (dy < 0 ? 1 : -1) : 0, height: height)
            }
    }

    private func turn(_ step: Int, height: CGFloat) {
        guard !settling, height > 0, let index = indices[currentID],
              step == 0 || works.count > 1 else { return }
        let target = works[(index + step + works.count) % works.count].id
        let revision = layoutRevision
        settling = true
        let animation: Animation = reduceMotion ? .easeOut(duration: 0.12) : .smooth(duration: 0.29, extraBounce: 0)
        withAnimation(animation, completionCriteria: .removed) {
            offset = -CGFloat(step) * height
        } completion: {
            guard layoutRevision == revision else { return }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                currentID = target
                position += step
                offset = 0
                settling = false
            }
        }
    }

    private func resetMotion() {
        layoutRevision += 1
        settling = false
        offset = 0
        vertical = nil
    }
}
