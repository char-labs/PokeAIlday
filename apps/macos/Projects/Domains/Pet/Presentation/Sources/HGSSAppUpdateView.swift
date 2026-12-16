import AppKit
import SwiftUI
import PetDomain

struct HGSSAppUpdateView: View {
    let state: AppUpdateDisplayState
    let onInstall: () -> Void
    let onRetry: () -> Void
    let onLater: () -> Void
    let onCancel: () -> Void
    var onOpenInstalled: () -> Void = {}
    var currentVersion = HGSSVersionNoticeView.currentVersion
    @State private var showingSupport = false
    /// Arrow-key focus over `actions`, in screen order; the primary action starts focused.
    @State private var cursor = 0

    private struct Action {
        let title: String
        var isPrimary = false
        var isEnabled = true
        let run: () -> Void
    }
    var body: some View {
        VStack(spacing: 12) {
            Text(state.policy?.isRequired == true ? L10n.t("업데이트가 필요해요") : L10n.t("앱 업데이트"))
                .font(HGSS.font(24, bold: true)).accessibilityAddTraits(.isHeader)
            Text(state.label).font(HGSS.font(18)).multilineTextAlignment(.center)
            if let release = state.policy?.targetRelease, state.installedVersion == nil {
                Text(L10n.t("현재 버전 {current} → 새 버전 {version}", ["current": currentVersion, "version": release.version])).font(HGSS.font(16))
                if state.stage == .available, state.needsRelocation {
                    Text(L10n.t("업데이트하면서 앱을 응용 프로그램 폴더로 옮겨요. 앱이 다시 시작돼요."))
                        .font(HGSS.font(16)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                } else if state.stage == .available {
                    ScrollView { Text(release.releaseNotes).font(HGSS.font(16)).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 60)
                }
            }
            if let reason = state.policy?.reason { Text(reason).font(HGSS.font(16)).multilineTextAlignment(.center) }
            if [.downloading, .validating, .extracting, .preparing, .installing, .checking].contains(state.stage) {
                VStack(spacing: 6) {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(HGSS.slate.opacity(0.3))
                            if let progress = state.progress {
                                Rectangle().fill(HGSS.green).frame(width: (geometry.size.width * progress / 2).rounded(.down) * 2)
                            }
                        }.clipShape(HGSSFrame(radius: HGSS.Radius.bar, insetAmount: 0))
                        .overlay { HGSSFrame(radius: HGSS.Radius.bar, insetAmount: 0).strokeBorder(HGSS.ink, lineWidth: 2) }
                    }.frame(height: 18)
                    if let progressText { Text(progressText).font(HGSS.font(16)).monospacedDigit() }
                    if state.isUpdating { Text(waitNote).font(HGSS.font(16)) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(state.label)
                .accessibilityValue([progressText, state.isUpdating ? waitNote : nil].compactMap { $0 }.joined(separator: " "))
            }
            if let error = state.error {
                Text(error).font(HGSS.font(15)).foregroundStyle(HGSS.ink).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            updateActions.padding(.top, offerActionSpacing)
        }
        .foregroundStyle(HGSS.ink)
        .padding(.top, offerActionSpacing)
        .padding(20).frame(width: 512, height: 384)
        .background(HGSS.paper)
        .overlay { HGSSFrame().stroke(HGSS.slate, lineWidth: 4).padding(6) }
        .alert(L10n.t("업데이트 지원 안내"), isPresented: $showingSupport) {
            Button(L10n.t("확인"), role: .cancel) {}
        } message: {
            Text(L10n.t("연결을 확인한 뒤 다시 확인을 눌러 주세요. 현재 OS에 설치 가능한 버전이 없다면 macOS 지원 버전과 공식 배포 안내를 확인해 주세요. 기존 게임 데이터는 그대로예요."))
        }
        .gameKeyboard(priority: 200) { key in
            switch key {
            case .confirm:
                if let focused { actions[focused].run() }
            case .up, .down, .left, .right:
                let enabled = actions.indices.filter { actions[$0].isEnabled }
                cursor = GameListNavigation.move(key, index: focused ?? 0, selectable: enabled)
            case .cancel, .back: if state.canDismiss { onLater() }
            case .pocket: return false
            default: break
            }
            return true
        }
    }

    // Top padding balances the extra gap so the title and notes stay in place.
    private var offerActionSpacing: CGFloat {
        state.stage == .available && state.policy?.decision == .optional && state.canInstall && !state.needsRelocation ? 16 : 0
    }

    private var actions: [Action] {
        var list: [Action] = []
        if state.canOpenInstalled {
            list.append(Action(title: L10n.t("설치된 앱 열기"), isPrimary: true, run: onOpenInstalled))
        } else if let page = downloadPage {
            list.append(Action(title: L10n.t("다운로드 페이지 열기"), isPrimary: true) { NSWorkspace.shared.open(page) })
        }
        if state.installedVersion == nil, downloadPage == nil,
           state.policy?.targetRelease != nil && [.available, .failed].contains(state.stage) {
            list.append(Action(title: L10n.t("업데이트"), isPrimary: true, isEnabled: state.canInstall, run: onInstall))
        }
        if state.canCancel { list.append(Action(title: L10n.t("다운로드 취소"), run: onCancel)) }
        if [.failed, .available].contains(state.stage) { list.append(Action(title: L10n.t("다시 확인"), run: onRetry)) }
        if state.blocksGameplay && [.available, .failed].contains(state.stage) {
            list.append(Action(title: L10n.t("지원 안내")) { showingSupport = true })
        }
        if state.canDismiss {
            list.append(Action(title: state.policy?.decision == .optional ? L10n.t("나중에") : L10n.t("닫기"), run: onLater))
        } else if state.blocksGameplay {
            list.append(Action(title: L10n.t("앱 종료")) { NSApplication.shared.terminate(nil) })
        }
        return list
    }

    /// The cursor, moved off an action that disappeared or is disabled.
    private var focused: Int? {
        let enabled = actions.indices.filter { actions[$0].isEnabled }
        return enabled.contains(cursor) ? cursor : enabled.first
    }

    private func actionButton(_ index: Int) -> some View {
        let action = actions[index]
        return Button(action.title) { cursor = index; action.run() }
            .buttonStyle(HGSSButtonStyle(selected: focused == index))
            .disabled(!action.isEnabled)
    }

    private var updateActions: some View {
        VStack(spacing: 12) {
            if !state.canOpenInstalled, downloadPage == nil, !state.installationConfigured, state.policy?.targetRelease != nil {
                Text(L10n.t("서명된 업데이트 배포가 아직 준비되지 않았어요.")).font(HGSS.font(14)).multilineTextAlignment(.center)
            }
            ForEach(actions.indices.filter { actions[$0].isPrimary }, id: \.self, content: actionButton)
            HStack(spacing: 12) {
                ForEach(actions.indices.filter { !actions[$0].isPrimary }, id: \.self, content: actionButton)
            }
        }
    }
    /// Releases without a signed artifact (or builds without Sparkle configured) are downloaded from the web page.
    private var downloadPage: URL? {
        guard !state.installationConfigured || state.policy?.targetRelease?.artifactBytes == 0,
              [.available, .failed].contains(state.stage) else { return nil }
        return state.policy?.targetRelease?.downloadPageURL
    }

    private var waitNote: String { L10n.t("금방 끝나요! 조금만 기다려 주세요.") }

    private var progressText: String? {
        if let progress = state.progress { return "\(Int(progress * 100))% · \(ByteCountFormatter.string(fromByteCount: Int64(clamping: state.received), countStyle: .file))" }
        if state.stage == .downloading { return L10n.t("{file} 받음 · 전체 크기 확인 중", ["file": "\(ByteCountFormatter.string(fromByteCount: Int64(clamping: state.received), countStyle: .file))"]) }
        return state.isUpdating ? nil : L10n.t("잠시 기다려 주세요")
    }
}

struct AppUpdateSettingsRow: View {
    var version = HGSSVersionNoticeView.currentVersion
    var isFocused = false
    let onCheck: () -> Void

    var body: some View {
        // Text above a left-aligned button, like the notification row.
        VStack(alignment: .leading, spacing: HGSS.Metrics.gap) {
            Text(L10n.t("버전 {version}", ["version": version])).font(HGSS.font(14))
            Button(L10n.t("업데이트 확인"), action: onCheck).buttonStyle(HGSSButtonStyle(selected: isFocused))
        }
    }
}
