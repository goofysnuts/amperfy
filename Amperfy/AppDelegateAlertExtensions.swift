//
//  AppDelegateAlertExtensions.swift
//  Amperfy
//
//  Created by Maximilian Bauer on 13.10.21.
//  Copyright (c) 2021 Maximilian Bauer. All rights reserved.
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

import AmperfyKit
import CoreData
import Foundation
import NotificationBannerSwift
import OSLog
import UIKit

extension AppDelegate {
  static var mainSceneDelegate: SceneDelegate? {
    UIApplication.shared.connectedScenes
      // only scenes that are attached
      .filter { $0.activationState.rawValue >= 0 }
      // sort order: foregroundActive < foregroundInactive < background
      // this places the active tab first
      .sorted { $0.activationState.rawValue < $1.activationState.rawValue }
      // only "main" scene delegates
      .compactMap { $0.delegate as? SceneDelegate }.first
  }

  public func closeAllButActiveMainTabs() {
    var allMainScenes = UIApplication.shared.connectedScenes
      // only scenes that are attached
      .filter { $0.activationState.rawValue >= 0 }
      // sort order: foregroundActive < foregroundInactive < background
      // this places the active tab first
      .sorted { $0.activationState.rawValue < $1.activationState.rawValue }
      // only "main" scene delegates
      .filter { $0.delegate is SceneDelegate }
    if !allMainScenes.isEmpty {
      allMainScenes.removeFirst()
    }
    for scene in allMainScenes {
      terminateScene(scene)
    }
  }

  private func terminateScene(_ scene: UIScene) {
    UIApplication.shared.requestSceneSessionDestruction(
      scene.session,
      options: nil,
      errorHandler: { error in
        os_log(
          "AppDelegate: terminateScene failed: %s",
          log: self.log,
          type: .info,
          error.localizedDescription
        )
      }
    )
  }

  static var window: UIWindow? {
    mainSceneDelegate?.window
  }

  static func rootViewController() -> UIViewController? {
    Self.window?.rootViewController
  }

  static func topViewController(
    base: UIViewController? =
      window?.rootViewController
  )
    -> UIViewController? {
    if base?.presentedViewController is UIAlertController {
      return base
    }
    if let nav = base as? UINavigationController {
      return topViewController(base: nav.visibleViewController)
    }
    if let tab = base as? TabBarVC {
      return tab
    }
    if let splitVC = base as? SplitVC {
      return splitVC
    }
    if let presented = base?.presentedViewController {
      return topViewController(base: presented)
    }
    return base
  }

  static var mainWindowHostVC: MainSceneHostingViewController? {
    guard let topView = Self.topViewController(),
          (UIApplication.shared.delegate as! AppDelegate).storage.settings.app.isLibrarySynced
    else { return nil }
    return AppStoryboard.Main.checkForMainWindow(vc: topView)
  }
}

// MARK: - AppDelegate + AlertDisplayable

extension AppDelegate: AlertDisplayable {
  func display(
    title: String,
    subtitle: String,
    style: LogEntryType,
    notificationBanner popupVC: UIViewController
  ) {
    // Duffel Bag: Hinweise als Liquid-Glass-Kapsel statt farbigem Banner
    GlassToast.shared.show(
      title: title,
      subtitle: subtitle,
      style: style,
      onTap: {
        guard let topView = Self.topViewController(), topView.presentedViewController == nil else { return }
        topView.present(popupVC, animated: true, completion: nil)
      }
    )
  }

  func display(popup popupVC: UIViewController) {
    guard let topView = Self.topViewController(),
          topView.presentedViewController == nil
    else { return }
    popupVC.modalPresentationStyle = .overCurrentContext
    popupVC.modalTransitionStyle = .crossDissolve
    topView.present(popupVC, animated: true, completion: nil)
  }

  func createPopupVC(
    topic: String,
    shortMessage: String,
    detailMessage: String,
    logType: LogEntryType
  )
    -> UIViewController {
    let popupVC = NotificationDetailVC()
    popupVC.display(title: topic, message: detailMessage, type: logType)
    return popupVC
  }
}

// MARK: - GlassToast (Duffel Bag)

/// Hinweis-Kapsel im Liquid-Glass-Stil oben auf dem Bildschirm. Kurze Hinweise verschwinden von selbst,
/// ein Fortschritt (Downloads) bleibt stehen und wird an Ort und Stelle aktualisiert.
@MainActor
final class GlassToast {
  static let shared = GlassToast()

  private var view: GlassToastView?
  private var hideTask: Task<(), Never>?
  /// gerade angezeigter Fortschritt (z. B. "downloads"); kurze Hinweise verdrängen ihn nicht
  private(set) var progressId: String?
  /// vom Nutzer weggewischter Fortschritt: bis zum Ende nicht wieder einblenden
  private var dismissedProgressId: String?

  func show(
    title: String,
    subtitle: String,
    style: LogEntryType = .info,
    symbol: String? = nil,
    onTap: (() -> ())? = nil
  ) {
    let isError = style == .error || style == .apiError
    let v = present()
    v.configure(
      title: title,
      subtitle: subtitle,
      symbol: symbol ?? (isError ? "exclamationmark.triangle.fill" : Self.symbol(forTopic: title)),
      tint: isError ? .systemRed : nil,
      progress: nil
    )
    v.onTap = onTap
    progressId = nil
    scheduleHide(after: isError ? 5 : 3)
  }

  /// Fortschritt anzeigen/aktualisieren (bleibt stehen, bis finishProgress kommt)
  func showProgress(id: String, title: String, subtitle: String, symbol: String, progress: Float) {
    if dismissedProgressId == id { return }
    // ein kurzer Hinweis läuft gerade -> nicht überschreiben, nächste Aktualisierung kommt gleich
    if progressId == nil, hideTask != nil, view != nil { return }
    let v = present()
    v.configure(title: title, subtitle: subtitle, symbol: symbol, tint: nil, progress: progress)
    v.onTap = nil
    progressId = id
    hideTask?.cancel()
    hideTask = nil
  }

  func finishProgress(id: String, title: String, subtitle: String, symbol: String, isError: Bool = false) {
    if dismissedProgressId == id { dismissedProgressId = nil }
    guard progressId == id || progressId == nil else { return }
    let v = present()
    v.configure(title: title, subtitle: subtitle, symbol: symbol, tint: isError ? .systemOrange : .systemGreen, progress: nil)
    progressId = nil
    scheduleHide(after: 3)
  }

  private static func symbol(forTopic topic: String) -> String {
    let t = topic.lowercased()
    if t.contains("song des tages") || t.contains("song of the day") { return "text.line.first.and.arrowtriangle.forward" }
    if t.contains("download") { return "arrow.down.circle.fill" }
    if t.contains("playlist") { return "music.note.list" }
    if t.contains("firetv") || t.contains("echo") { return "hifispeaker.fill" }
    return "info.circle.fill"
  }

  private func present() -> GlassToastView {
    if let view, view.superview != nil { return view }
    let v = GlassToastView()
    guard let window = UIApplication.shared.mainWindow ?? UIApplication.shared.connectedScenes
      .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first
    else { return v }
    window.addSubview(v)
    v.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      v.topAnchor.constraint(equalTo: window.safeAreaLayoutGuide.topAnchor, constant: 6),
      v.centerXAnchor.constraint(equalTo: window.centerXAnchor),
      v.leadingAnchor.constraint(greaterThanOrEqualTo: window.leadingAnchor, constant: 16),
      v.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
    ])
    v.onDismiss = { [weak self] in
      guard let self else { return }
      if let progressId = self.progressId { self.dismissedProgressId = progressId }
      self.hide()
    }
    view = v
    window.layoutIfNeeded()
    v.alpha = 0
    v.transform = CGAffineTransform(translationX: 0, y: -40).scaledBy(x: 0.92, y: 0.92)
    UIView.animate(
      withDuration: UIAccessibility.isReduceMotionEnabled ? 0.2 : 0.5, delay: 0,
      usingSpringWithDamping: 0.78, initialSpringVelocity: 0, options: [.allowUserInteraction]
    ) {
      v.alpha = 1
      v.transform = .identity
    }
    return v
  }

  private func scheduleHide(after seconds: Double) {
    hideTask?.cancel()
    hideTask = Task { @MainActor [weak self] in
      try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
      guard !Task.isCancelled else { return }
      self?.hide()
    }
  }

  func hide() {
    hideTask?.cancel()
    hideTask = nil
    progressId = nil
    guard let v = view else { return }
    view = nil
    UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseIn]) {
      v.alpha = 0
      v.transform = CGAffineTransform(translationX: 0, y: -30).scaledBy(x: 0.95, y: 0.95)
    } completion: { _ in
      v.removeFromSuperview()
    }
  }
}

final class GlassToastView: UIView {
  var onTap: (() -> ())?
  var onDismiss: (() -> ())?

  private let glass = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
  private let icon = UIImageView()
  private let titleLabel = UILabel()
  private let subtitleLabel = UILabel()
  private let progressView = UIProgressView(progressViewStyle: .default)

  init() {
    super.init(frame: .zero)
    glass.translatesAutoresizingMaskIntoConstraints = false
    glass.layer.cornerRadius = 26
    glass.layer.cornerCurve = .continuous
    glass.clipsToBounds = true
    addSubview(glass)

    icon.contentMode = .scaleAspectFit
    icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
    icon.setContentHuggingPriority(.required, for: .horizontal)
    titleLabel.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
    titleLabel.adjustsFontForContentSizeCategory = true
    subtitleLabel.font = .preferredFont(forTextStyle: .footnote)
    subtitleLabel.adjustsFontForContentSizeCategory = true
    subtitleLabel.textColor = .secondaryLabel
    subtitleLabel.numberOfLines = 2
    progressView.progressTintColor = tintColor
    progressView.trackTintColor = UIColor.label.withAlphaComponent(0.12)

    let texts = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel, progressView])
    texts.axis = .vertical
    texts.spacing = 2
    texts.setCustomSpacing(8, after: subtitleLabel)
    let row = UIStackView(arrangedSubviews: [icon, texts])
    row.alignment = .center
    row.spacing = 12
    row.translatesAutoresizingMaskIntoConstraints = false
    glass.contentView.addSubview(row)

    NSLayoutConstraint.activate([
      glass.topAnchor.constraint(equalTo: topAnchor),
      glass.bottomAnchor.constraint(equalTo: bottomAnchor),
      glass.leadingAnchor.constraint(equalTo: leadingAnchor),
      glass.trailingAnchor.constraint(equalTo: trailingAnchor),
      row.topAnchor.constraint(equalTo: glass.contentView.topAnchor, constant: 12),
      row.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor, constant: -12),
      row.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: 16),
      row.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -20),
      icon.widthAnchor.constraint(equalToConstant: 26),
      progressView.widthAnchor.constraint(greaterThanOrEqualToConstant: 200),
    ])

    layer.shadowColor = UIColor.black.cgColor
    layer.shadowOpacity = 0.18
    layer.shadowRadius = 18
    layer.shadowOffset = CGSize(width: 0, height: 8)
    isAccessibilityElement = true
    accessibilityTraits = [.staticText]

    addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(panned(_:))))
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  func configure(title: String, subtitle: String, symbol: String, tint: UIColor?, progress: Float?) {
    titleLabel.text = title
    subtitleLabel.text = subtitle
    subtitleLabel.isHidden = subtitle.isEmpty
    icon.image = UIImage(systemName: symbol) ?? UIImage(systemName: "info.circle.fill")
    icon.tintColor = tint ?? tintColor
    progressView.isHidden = progress == nil
    if let progress { progressView.setProgress(progress, animated: true) }
    accessibilityLabel = subtitle.isEmpty ? title : "\(title), \(subtitle)"
    UIAccessibility.post(notification: .announcement, argument: accessibilityLabel)
  }

  @objc
  private func tapped() {
    onTap?()
    onDismiss?()
  }

  @objc
  private func panned(_ g: UIPanGestureRecognizer) {
    let y = g.translation(in: self).y
    switch g.state {
    case .changed:
      transform = CGAffineTransform(translationX: 0, y: y < 0 ? y : y / 6)
    case .ended, .cancelled:
      if y < -20 || g.velocity(in: self).y < -300 {
        onDismiss?()
      } else {
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0) {
          self.transform = .identity
        }
      }
    default:
      break
    }
  }
}

private extension UIFont {
  func withWeight(_ weight: UIFont.Weight) -> UIFont {
    let descriptor = fontDescriptor.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: weight]])
    return UIFont(descriptor: descriptor, size: 0)
  }
}

// MARK: - DownloadProgressMonitor (Duffel Bag)

/// Zeigt, ob gerade Titel heruntergeladen werden, wie viele es sind und wann alles fertig ist.
/// Zählt offene Downloads direkt in der Datenbank – egal, von wo der Download gestartet wurde.
@MainActor
final class DownloadProgressMonitor {
  static let shared = DownloadProgressMonitor()
  private static let toastId = "downloads"

  private var timer: Timer?
  private var batchTotal = 0
  private var lastPending = 0
  private var batchStart = Date()
  private var lastChange = Date()
  private var appDelegateRef: AppDelegate { UIApplication.shared.delegate as! AppDelegate }

  func start() {
    guard timer == nil else { return }
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
      Task { @MainActor in DownloadProgressMonitor.shared.tick() }
    }
    NotificationCenter.default.addObserver(
      forName: DuffelDownloadFeedback.notification, object: nil, queue: .main
    ) { note in
      guard let feedback = note.userInfo?["feedback"] as? DuffelDownloadFeedback else { return }
      Task { @MainActor in DownloadProgressMonitor.shared.show(feedback) }
    }
  }

  private func show(_ feedback: DuffelDownloadFeedback) {
    switch feedback {
    case let .alreadyCached(count):
      GlassToast.shared.show(
        title: T("Bereits heruntergeladen"),
        subtitle: count == 1 ? T("Der Titel ist schon offline verfügbar.") : T("Alle Titel sind schon offline verfügbar."),
        symbol: "checkmark.circle.fill"
      )
    case .storageLimit:
      GlassToast.shared.show(
        title: T("Download nicht möglich"),
        subtitle: T("Das Speicherlimit für Downloads ist erreicht."),
        style: .error
      )
    }
  }

  private func count(_ predicate: NSPredicate) -> Int {
    let request: NSFetchRequest<DownloadMO> = DownloadMO.fetchRequest()
    request.predicate = predicate
    return (try? appDelegateRef.storage.main.context.count(for: request)) ?? 0
  }

  private func tick() {
    let pending = count(NSPredicate(format: "playable != nil AND finishDate == nil AND errorDate == nil"))
    defer { lastPending = pending }
    if pending == 0 {
      guard batchTotal > 0 else { return }
      let failed = count(NSPredicate(format: "playable != nil AND errorDate >= %@", batchStart as NSDate))
      let done = max(0, batchTotal - failed)
      GlassToast.shared.finishProgress(
        id: Self.toastId,
        title: failed == 0 ? T("Download fertig") : T("Download beendet"),
        subtitle: failed == 0
          ? (done == 1 ? T("1 Titel offline verfügbar") : "\(done) " + T("Titel offline verfügbar"))
          : "\(done) " + T("geladen") + " · \(failed) " + T("fehlgeschlagen"),
        symbol: failed == 0 ? "checkmark.circle.fill" : "exclamationmark.circle.fill",
        isError: failed > 0
      )
      batchTotal = 0
      return
    }
    if batchTotal == 0 {
      batchTotal = pending
      batchStart = Date()
      lastChange = Date()
    } else if pending > lastPending {
      // neue Titel kamen dazu
      batchTotal += pending - lastPending
    }
    if pending != lastPending { lastChange = Date() }
    let done = max(0, batchTotal - pending)
    var subtitle = "\(done) " + T("von") + " \(batchTotal) " + T("Titeln")
    if !appDelegateRef.storage.settings.user.isOnlineMode {
      subtitle = T("Offline-Modus ist an – Download wartet")
    } else if Date().timeIntervalSince(lastChange) > 30, done == 0 {
      subtitle = T("Wartet auf Verbindung zum Server …")
    }
    GlassToast.shared.showProgress(
      id: Self.toastId,
      title: T("Wird heruntergeladen"),
      subtitle: subtitle,
      symbol: "arrow.down.circle.fill",
      progress: batchTotal > 0 ? Float(done) / Float(batchTotal) : 0
    )
  }
}
