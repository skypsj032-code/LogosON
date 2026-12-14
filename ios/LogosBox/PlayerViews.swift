import AVKit
import SwiftUI

/// A video view for the shared player (mini bar). Registered so it can be detached in the background.
struct PlayerSurface: UIViewRepresentable {
    let playback: Playback

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspectFill
        playback.attach(view)
        return view
    }

    func updateUIView(_ uiView: PlayerLayerView, context: Context) {}
}

/// Hosts the single full-player layer that PiP is bound to.
struct FullVideoHost: UIViewRepresentable {
    let playback: Playback

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        host(in: container)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        if playback.fullVideoView.superview !== container { host(in: container) }
    }

    private func host(in container: UIView) {
        let video = playback.fullVideoView
        video.removeFromSuperview()
        video.frame = container.bounds
        video.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(video)
    }
}

struct MiniPlaybackBar: View {
    @ObservedObject var playback: Playback
    let title: String

    var body: some View {
        VStack(spacing: 0) {
            MiniProgress(clock: playback.clock, live: playback.item?.isLive == true)
            HStack(spacing: 12) {
                PlayerSurface(playback: playback)
                    .frame(width: 96, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { playback.toggle() } label: {
                    Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: Theme.touch, height: Theme.touch)
                }
                .accessibilityLabel(playback.isPlaying ? "일시정지" : "재생")
                Button { playback.stop() } label: {
                    Image(systemName: "xmark").frame(width: Theme.touch, height: Theme.touch)
                }
                .accessibilityLabel("재생 종료")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(.regularMaterial)
        .contentShape(Rectangle())
        .onTapGesture { playback.expanded = true }
        .gesture(DragGesture(minimumDistance: 12).onEnded { value in
            if value.translation.height < -24 { playback.expanded = true }
        })
        .accessibilityAction(named: "재생 화면 열기") { playback.expanded = true }
    }
}

private struct MiniProgress: View {
    @ObservedObject var clock: PlaybackClock
    let live: Bool

    var body: some View {
        GeometryReader { geo in
            Rectangle()
                .fill(Theme.accent)
                .frame(width: live || clock.duration <= 0 ? 0 : geo.size.width * min(1, clock.position / clock.duration))
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

struct FullPlayerView: View {
    @ObservedObject var playback: Playback
    @ObservedObject var clock: PlaybackClock
    @State private var scrubbing = false
    @State private var scrubValue: Double = 0

    private var live: Bool { playback.item?.isLive == true }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 4) {
                Button { playback.expanded = false } label: {
                    Image(systemName: "chevron.down")
                        .font(.title3.weight(.semibold))
                        .frame(width: Theme.touch, height: Theme.touch)
                }
                .accessibilityLabel("작게 보기")
                Spacer()
                if playback.pipSupported {
                    Button { playback.togglePictureInPicture() } label: {
                        Image(systemName: playback.pipActive ? "pip.exit" : "pip.enter")
                            .font(.title3)
                            .frame(width: Theme.touch, height: Theme.touch)
                    }
                    .accessibilityLabel("PiP")
                }
                if !live {
                    Menu {
                        ForEach(Playback.speeds, id: \.self) { value in
                            Button { playback.setSpeed(value) } label: {
                                if value == playback.speed {
                                    Label(speedText(value), systemImage: "checkmark")
                                } else {
                                    Text(speedText(value))
                                }
                            }
                        }
                    } label: {
                        Text(speedText(playback.speed))
                            .font(.headline.monospacedDigit())
                            .frame(minWidth: Theme.touch, minHeight: Theme.touch)
                    }
                    .accessibilityLabel("재생 속도")
                }
            }
            .padding(.horizontal, 8)

            FullVideoHost(playback: playback)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    if playback.buffering {
                        ProgressView().controlSize(.large).tint(.white)
                    }
                }

            VStack(alignment: .leading, spacing: 6) {
                if live {
                    HStack(spacing: 6) {
                        PulseDot()
                        Text("LIVE").font(.caption.weight(.bold)).foregroundStyle(.red)
                    }
                }
                Text(playback.title ?? "")
                    .font(.title3.weight(.semibold))
                    .lineLimit(3)
                if let date = playback.item?.date, !date.isEmpty {
                    Text(date).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)

            if !live {
                VStack(spacing: 4) {
                    Slider(
                        value: Binding(
                            get: { scrubbing ? scrubValue : min(clock.position, max(clock.duration, 1)) },
                            set: { scrubValue = $0 }
                        ),
                        in: 0 ... max(clock.duration, 1),
                        onEditingChanged: { editing in
                            if editing {
                                scrubValue = clock.position
                                scrubbing = true
                            } else {
                                playback.seek(to: scrubValue)
                                scrubbing = false
                            }
                        }
                    )
                    .accessibilityLabel("재생 위치")
                    HStack {
                        Text(clockText(scrubbing ? scrubValue : clock.position))
                        Spacer()
                        Text(clockText(clock.duration))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
            }

            HStack(spacing: 40) {
                if !live {
                    Button { playback.skip(-15) } label: {
                        Image(systemName: "gobackward.15").font(.title).frame(width: 56, height: 56)
                    }
                    .accessibilityLabel("15초 뒤로")
                }
                Button { playback.toggle() } label: {
                    Image(systemName: playback.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 64))
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(playback.isPlaying ? "일시정지" : "재생")
                if !live {
                    Button { playback.skip(15) } label: {
                        Image(systemName: "goforward.15").font(.title).frame(width: 56, height: 56)
                    }
                    .accessibilityLabel("15초 앞으로")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 12)
        .tint(Theme.accent)
    }
}
