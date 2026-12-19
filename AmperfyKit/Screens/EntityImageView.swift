//
//  EntityImageView.swift
//  AmperfyKit
//
//  Created by Maximilian Bauer on 20.02.22.
//  Copyright (c) 2022 Maximilian Bauer. All rights reserved.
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

import Foundation
import UIKit

open class EntityImageView: UIView {
  @IBOutlet
  weak var singleImage: LibraryEntityImage!
  @IBOutlet
  weak var quadImage1: LibraryEntityImage!
  @IBOutlet
  weak var quadImage2: LibraryEntityImage!
  @IBOutlet
  weak var quadImage3: LibraryEntityImage!
  @IBOutlet
  weak var quadImage4: LibraryEntityImage!

  private var view: UIView!

  private var quadImages: [LibraryEntityImage] {
    [
      quadImage1,
      quadImage2,
      quadImage3,
      quadImage4,
    ]
  }

  required public init?(coder aDecoder: NSCoder) {
    super.init(coder: aDecoder)
    loadViewFromNib()
  }

  override public init(frame: CGRect) {
    super.init(frame: frame)
    loadViewFromNib()
  }

  public func loadViewFromNib() {
    let bundle = Bundle(for: type(of: self))
    let nib = UINib(nibName: String(describing: type(of: self)), bundle: bundle)
    let view = nib.instantiate(withOwner: self, options: nil).first as! UIView
    view.frame = bounds
    view.autoresizingMask = [
      UIView.AutoresizingMask.flexibleWidth,
      UIView.AutoresizingMask.flexibleHeight,
    ]
    addSubview(view)
    self.view = view

    backgroundColor = .clear

    layer.masksToBounds = true
    self.view.backgroundColor = .clear
    self.view.layoutMargins = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
    quadImages[0].layer.maskedCorners = [
      .layerMinXMinYCorner,
      .layerMaxXMinYCorner,
      .layerMinXMaxYCorner,
      .layerMaxXMaxYCorner,
    ]
    quadImages[0].layer.maskedCorners = [.layerMinXMinYCorner]
    quadImages[1].layer.maskedCorners = [.layerMaxXMinYCorner]
    quadImages[2].layer.maskedCorners = [.layerMinXMaxYCorner]
    quadImages[3].layer.maskedCorners = [.layerMaxXMaxYCorner]
  }

  public func display(
    theme: ThemePreference,
    container: PlayableContainable,
    cornerRadius: CornerRadius = .small
  ) {
    display(
      theme: theme,
      collection: container.getArtworkCollection(theme: theme),
      cornerRadius: cornerRadius
    )
    displayServerCoverIfAvailable(container: container)
    updateDownloadBadge(container: container)
  }

  // MARK: Duffel Bag – Symbol für komplett heruntergeladene Alben/Playlists

  private var downloadBadge: UIImageView?

  private func updateDownloadBadge(container: PlayableContainable) {
    // shortcut: wird beim nächsten Anzeigen der Zelle aktualisiert, nicht live während des Downloads
    let isComplete: Bool = {
      guard container is Album || container is Playlist else { return false }
      let playables = container.playables
      return !playables.isEmpty && playables.isCachedCompletely
    }()
    guard isComplete else {
      downloadBadge?.isHidden = true
      return
    }
    let badge = downloadBadge ?? {
      let v = UIImageView()
      v.translatesAutoresizingMaskIntoConstraints = false
      v.contentMode = .scaleAspectFit
      v.preferredSymbolConfiguration = UIImage.SymbolConfiguration(paletteColors: [.white, .systemGreen])
      v.image = UIImage(systemName: "arrow.down.circle.fill")
      v.layer.shadowColor = UIColor.black.cgColor
      v.layer.shadowOpacity = 0.3
      v.layer.shadowRadius = 2
      v.layer.shadowOffset = CGSize(width: 0, height: 1)
      v.isAccessibilityElement = true
      v.accessibilityLabel = T("Heruntergeladen")
      addSubview(v)
      let size = v.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.2)
      size.priority = .defaultHigh
      NSLayoutConstraint.activate([
        size,
        v.widthAnchor.constraint(lessThanOrEqualToConstant: 26),
        v.widthAnchor.constraint(greaterThanOrEqualToConstant: 14),
        v.heightAnchor.constraint(equalTo: v.widthAnchor),
        v.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
        v.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
      ])
      downloadBadge = v
      return v
    }()
    badge.isHidden = false
    bringSubviewToFront(badge)
  }

  // MARK: FireSonic – playlist covers from the server (Navidrome)

  private var coverOverlay: UIImageView?
  private var coverRequestKey: String?

  private func hideCoverOverlay() {
    coverRequestKey = nil
    coverOverlay?.isHidden = true
    coverOverlay?.image = nil
  }

  private func showCoverOverlay(_ image: UIImage) {
    let overlay: UIImageView
    if let coverOverlay {
      overlay = coverOverlay
    } else {
      overlay = UIImageView(frame: bounds)
      overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      overlay.contentMode = .scaleAspectFill
      overlay.clipsToBounds = true
      overlay.isUserInteractionEnabled = false
      addSubview(overlay)
      coverOverlay = overlay
    }
    bringSubviewToFront(overlay)
    if let downloadBadge { bringSubviewToFront(downloadBadge) }
    overlay.image = image
    overlay.isHidden = false
  }

  private func displayServerCoverIfAvailable(container: PlayableContainable) {
    if let genre = container as? Genre, let accountInfo = genre.account?.info {
      displayGenreCover(genre: genre, accountInfo: accountInfo)
      return
    }
    if let playlist = container as? Playlist, let accountInfo = playlist.account?.info,
       let custom = BlackboxCustomCover.image(playlistId: playlist.id, account: accountInfo) {
      coverRequestKey = "custom:" + playlist.id
      showCoverOverlay(custom)
      return
    }
    guard let playlist = container as? Playlist,
          let accountInfo = playlist.account?.info,
          let coverArtId = PlaylistCategoryRegistry.coverArtId(ofPlaylistId: playlist.id)
    else {
      hideCoverOverlay()
      return
    }
    let loader = PlaylistCoverLoader.shared
    if let cached = loader.cachedImage(coverArtId: coverArtId) {
      coverRequestKey = coverArtId
      showCoverOverlay(cached)
      return
    }
    hideCoverOverlay()
    coverRequestKey = coverArtId
    Task { @MainActor [weak self] in
      guard let image = await loader.image(coverArtId: coverArtId, accountInfo: accountInfo)
      else { return }
      guard let self, self.coverRequestKey == coverArtId else { return }
      self.showCoverOverlay(image)
    }
  }

  /// Blackbox: Genre-Kachel – erzeugtes Genre-Cover von Blackbox Request, sonst das Cover eines Albums
  private func displayGenreCover(genre: Genre, accountInfo: AccountInfo) {
    let name = genre.name
    let key = "genre:" + name
    coverRequestKey = key
    if let generated = GenreCoverResolver.shared.cachedGeneratedCover(genre: name) {
      showCoverOverlay(generated)
      return
    }
    if let id = GenreCoverResolver.shared.cachedCoverArtId(genre: name),
       let cached = PlaylistCoverLoader.shared.cachedImage(coverArtId: id) {
      showCoverOverlay(cached)
    } else {
      // nicht hideCoverOverlay(): das setzt coverRequestKey zurück und das nachgeladene Cover würde verworfen
      showCoverOverlay(GenreCoverResolver.shared.placeholder(genre: name))
    }
    Task { @MainActor [weak self] in
      if let generated = await GenreCoverResolver.shared.generatedCover(genre: name) {
        guard let self, self.coverRequestKey == key else { return }
        self.showCoverOverlay(generated)
        return
      }
      var image: UIImage?
      if let id = await GenreCoverResolver.shared.coverArtId(genre: name, accountInfo: accountInfo) {
        image = await PlaylistCoverLoader.shared.image(coverArtId: id, accountInfo: accountInfo)
      }
      // Duffel Bag: nie ein leeres Genre-Cover – sonst eine gezeichnete Kachel mit dem Genre-Namen
      let final = image ?? GenreCoverResolver.shared.placeholder(genre: name)
      guard let self, self.coverRequestKey == key else { return }
      self.showCoverOverlay(final)
    }
  }

  public func configureStyling(
    image: UIImage,
    imageSizeType: ArtworkIconSizeType,
    imageTintColor: UIColor,
    backgroundColor: UIColor
  ) {
    hideCoverOverlay()
    singleImage.tintColor = imageTintColor
    view.backgroundColor = backgroundColor
    view.layoutMargins = UIEdgeInsets(
      top: imageSizeType.rawValue,
      left: imageSizeType.rawValue,
      bottom: imageSizeType.rawValue,
      right: imageSizeType.rawValue
    )
    let modImage = image.withRenderingMode(.alwaysTemplate)
    singleImage.display(image: modImage)
  }

  private func display(
    theme: ThemePreference,
    collection: ArtworkCollection,
    cornerRadius: CornerRadius = .small
  ) {
    layer.cornerRadius = cornerRadius.asCGFloat
    quadImages.forEach { $0.isHidden = true }
    singleImage.isHidden = false

    if let quadEntities = collection.quadImageEntity {
      if quadEntities.count > 1 {
        // check if all images are the same
        if Set(quadEntities.compactMap { $0.artwork?.id }).count == 1 {
          singleImage.displayAndUpdate(entity: quadEntities.first!)
        } else {
          singleImage.isHidden = true
          quadImages.forEach {
            $0.display(image: UIImage.getGeneratedArtwork(theme: theme, artworkType: .song))
            $0.isHidden = false
          }
          for (index, entity) in quadEntities.enumerated() {
            guard index < quadImages.count else { break }
            quadImages[index].display(entity: entity)
          }
        }
      } else if let firstEntity = quadEntities.first {
        singleImage.displayAndUpdate(entity: firstEntity)
      } else {
        singleImage.display(artworkType: collection.defaultArtworkType)
      }
    } else if let singleEntity = collection.singleImageEntity {
      singleImage.displayAndUpdate(entity: singleEntity)
    } else {
      singleImage.display(artworkType: collection.defaultArtworkType)
    }
  }
}

// MARK: - PlaylistCoverLoader

/// FireSonic: loads playlist covers (getCoverArt with the playlist's coverArt id) and caches
/// them in memory and in the caches directory. Navidrome changes the coverArt id when the
/// image changes, so the id is a safe cache key.
@MainActor
public final class PlaylistCoverLoader {
  public static let shared = PlaylistCoverLoader()

  private let memory = NSCache<NSString, UIImage>()
  private var running = [String: Task<UIImage?, Never>]()
  private var failed = [String: Date]()

  private lazy var directory: URL = {
    let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    let dir = base.appendingPathComponent("FireSonicPlaylistCovers", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }()

  private func fileURL(coverArtId: String) -> URL {
    let safe = coverArtId.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" }
    return directory.appendingPathComponent(String(safe) + ".img")
  }

  public func cachedImage(coverArtId: String) -> UIImage? {
    if let image = memory.object(forKey: coverArtId as NSString) { return image }
    if let data = try? Data(contentsOf: fileURL(coverArtId: coverArtId)),
       let image = UIImage(data: data) {
      memory.setObject(image, forKey: coverArtId as NSString)
      return image
    }
    return nil
  }

  public func image(coverArtId: String, accountInfo: AccountInfo) async -> UIImage? {
    if let cached = cachedImage(coverArtId: coverArtId) { return cached }
    if let failedAt = failed[coverArtId], Date().timeIntervalSince(failedAt) < 300 { return nil }
    if let task = running[coverArtId] { return await task.value }

    let api = AmperKit.shared.getMeta(accountInfo).backendApi
    let target = fileURL(coverArtId: coverArtId)
    let task = Task<UIImage?, Never> {
      guard let url = try? await api.generateUrl(forArtworkId: coverArtId) else { return nil }
      var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
      var items = components?.queryItems ?? []
      if !items.contains(where: { $0.name == "size" }) {
        items.append(URLQueryItem(name: "size", value: "600"))
        components?.queryItems = items
      }
      var request = URLRequest(url: components?.url ?? url)
      request.timeoutInterval = 30
      for (key, value) in api.httpHeaders {
        request.setValue(value, forHTTPHeaderField: key)
      }
      guard let result = try? await URLSession.shared.data(for: request) else { return nil }
      let data = result.0
      let statusCode = (result.1 as? HTTPURLResponse)?.statusCode ?? 200
      guard statusCode < 300, let image = UIImage(data: data) else { return nil }
      try? data.write(to: target, options: .atomic)
      return await image.byPreparingForDisplay() ?? image
    }
    running[coverArtId] = task
    let image = await task.value
    running[coverArtId] = nil
    if let image {
      memory.setObject(image, forKey: coverArtId as NSString)
    } else {
      failed[coverArtId] = Date()
    }
    return image
  }
}


// MARK: - GenreCoverResolver

/// Blackbox: Cover für Genres – das Cover eines (meistgespielten) Albums des Genres.
@MainActor
public final class GenreCoverResolver {
  public static let shared = GenreCoverResolver()
  private static let storeKey = "blackbox.genreCovers"
  private var ids: [String: String]
  private var running = [String: Task<String?, Never>]()

  private init() {
    ids = UserDefaults.standard.dictionary(forKey: Self.storeKey) as? [String: String] ?? [:]
  }

  public func cachedCoverArtId(genre: String) -> String? { ids[genre] }

  private let placeholders = NSCache<NSString, UIImage>()

  /// gezeichnete Genre-Kachel (Farbverlauf je Genre + Name) als letzter Ausweg
  public func placeholder(genre: String) -> UIImage {
    if let cached = placeholders.object(forKey: genre as NSString) { return cached }
    var hash: UInt64 = 5381
    for b in genre.lowercased().utf8 { hash = (hash &* 33) &+ UInt64(b) }
    let hue = CGFloat(hash % 360) / 360
    let c1 = UIColor(hue: hue, saturation: 0.62, brightness: 0.78, alpha: 1)
    let c2 = UIColor(hue: (hue + 0.09).truncatingRemainder(dividingBy: 1), saturation: 0.75, brightness: 0.38, alpha: 1)
    let size = CGSize(width: 600, height: 600)
    let image = UIGraphicsImageRenderer(size: size).image { ctx in
      let cg = ctx.cgContext
      let colors = [c1.cgColor, c2.cgColor] as CFArray
      if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
        cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
      }
      let style = NSMutableParagraphStyle()
      style.alignment = .left
      style.lineBreakMode = .byWordWrapping
      let attrs: [NSAttributedString.Key: Any] = [
        .font: UIFont.systemFont(ofSize: 76, weight: .heavy),
        .foregroundColor: UIColor.white,
        .paragraphStyle: style,
      ]
      let rect = CGRect(x: 44, y: 44, width: size.width - 88, height: size.height - 88)
      let text = NSAttributedString(string: genre, attributes: attrs)
      let bounds = text.boundingRect(with: rect.size, options: [.usesLineFragmentOrigin], context: nil)
      text.draw(with: CGRect(x: rect.minX, y: rect.maxY - min(bounds.height, rect.height), width: rect.width, height: rect.height),
                options: [.usesLineFragmentOrigin], context: nil)
    }
    placeholders.setObject(image, forKey: genre as NSString)
    return image
  }

  // MARK: erzeugte Genre-Cover (Blackbox Request, /api/genre-cover)

  private let generated = NSCache<NSString, UIImage>()
  private var generatedFailed = [String: Date]()
  private var generatedRunning = [String: Task<UIImage?, Never>]()

  private var requestBase: String? {
    let url = (UserDefaults.standard.string(forKey: "blackbox.request.url") ?? "")
      .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
    return url.isEmpty ? nil : (url.contains("://") ? url : "http://" + url)
  }

  private func generatedFile(_ genre: String) -> URL {
    let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("BlackboxGenreCovers", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let safe = genre.lowercased().unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
    return dir.appendingPathComponent(safe + ".jpg")
  }

  public func cachedGeneratedCover(genre: String) -> UIImage? {
    guard requestBase != nil else { return nil }
    if let image = generated.object(forKey: genre as NSString) { return image }
    let file = generatedFile(genre)
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
          let date = attrs[.modificationDate] as? Date,
          Date().timeIntervalSince(date) < 3 * 24 * 3600,
          let data = try? Data(contentsOf: file),
          let image = UIImage(data: data)
    else { return nil }
    generated.setObject(image, forKey: genre as NSString)
    return image
  }

  public func generatedCover(genre: String) async -> UIImage? {
    if let image = cachedGeneratedCover(genre: genre) { return image }
    guard let base = requestBase else { return nil }
    if let failedAt = generatedFailed[genre], Date().timeIntervalSince(failedAt) < 600 { return nil }
    if let task = generatedRunning[genre] { return await task.value }
    let file = generatedFile(genre)
    let apiKey = UserDefaults.standard.string(forKey: "blackbox.request.apikey") ?? ""
    let task = Task<UIImage?, Never> {
      var comps = URLComponents(string: base + "/api/genre-cover")
      comps?.queryItems = [URLQueryItem(name: "name", value: genre)]
      guard let url = comps?.url else { return nil }
      var request = URLRequest(url: url, timeoutInterval: 30)
      if !apiKey.isEmpty { request.setValue(apiKey, forHTTPHeaderField: "X-Api-Key") }
      guard let (data, response) = try? await URLSession.shared.data(for: request),
            (response as? HTTPURLResponse)?.statusCode == 200,
            let image = UIImage(data: data)
      else { return nil }
      try? data.write(to: file, options: .atomic)
      return image
    }
    generatedRunning[genre] = task
    let image = await task.value
    generatedRunning[genre] = nil
    if let image {
      generated.setObject(image, forKey: genre as NSString)
    } else {
      generatedFailed[genre] = Date()
    }
    return image
  }

  public func coverArtId(genre: String, accountInfo: AccountInfo) async -> String? {
    if let id = ids[genre] { return id }
    if let task = running[genre] { return await task.value }
    let api = AmperKit.shared.getMeta(accountInfo).backendApi
    let task = Task<String?, Never> {
      let query = [
        URLQueryItem(name: "type", value: "byGenre"), URLQueryItem(name: "genre", value: genre),
        URLQueryItem(name: "size", value: "20"), URLQueryItem(name: "f", value: "json"),
      ]
      guard let url = try? await api.generateUrl(forAction: "getAlbumList2", query: query) else { return nil }
      var request = URLRequest(url: url, timeoutInterval: 20)
      for (k, v) in api.httpHeaders { request.setValue(v, forHTTPHeaderField: k) }
      guard let data = try? await URLSession.shared.data(for: request).0,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let resp = json["subsonic-response"] as? [String: Any],
            let albums = (resp["albumList2"] as? [String: Any])?["album"] as? [[String: Any]]
      else { return nil }
      // bevorzugt das meistgespielte Album mit Cover
      let withCover = albums.filter { ($0["coverArt"] as? String)?.isEmpty == false }
      let best = withCover.max { ($0["playCount"] as? Int ?? 0) < ($1["playCount"] as? Int ?? 0) }
      return best?["coverArt"] as? String
    }
    running[genre] = task
    let id = await task.value
    running[genre] = nil
    if let id {
      ids[genre] = id
      UserDefaults.standard.set(ids, forKey: Self.storeKey)
    }
    return id
  }
}


// MARK: - Blackbox: eigene Cover für Playlists (auf dem Gerät gespeichert)

public enum BlackboxCustomCover {
  public static let changedNotification = Notification.Name("BlackboxCustomCoverChanged")
  nonisolated(unsafe) private static let cache = NSCache<NSString, UIImage>()
  nonisolated(unsafe) private static let missing = NSCache<NSString, NSNumber>()

  private static var directory: URL {
    let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("BlackboxPlaylistCovers", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  private static func key(_ playlistId: String, _ account: AccountInfo) -> String {
    let raw = account.ident + "-" + playlistId
    return raw.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }.joined()
  }

  private static func file(_ playlistId: String, _ account: AccountInfo) -> URL {
    directory.appendingPathComponent(key(playlistId, account) + ".jpg")
  }

  public static func image(playlistId: String, account: AccountInfo) -> UIImage? {
    let k = key(playlistId, account)
    if let img = cache.object(forKey: k as NSString) { return img }
    if missing.object(forKey: k as NSString) != nil { return nil }
    guard let data = try? Data(contentsOf: file(playlistId, account)), let img = UIImage(data: data) else {
      missing.setObject(1, forKey: k as NSString)
      return nil
    }
    cache.setObject(img, forKey: k as NSString)
    return img
  }

  public static func hasCover(playlistId: String, account: AccountInfo) -> Bool {
    image(playlistId: playlistId, account: account) != nil
  }

  /// Ändert sich, wenn das Cover getauscht wird (für das Neuzeichnen der Kacheln)
  public static func version(playlistId: String, account: AccountInfo) -> String? {
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: file(playlistId, account).path),
          let date = attrs[.modificationDate] as? Date else { return nil }
    return "custom-\(Int(date.timeIntervalSince1970))"
  }

  @MainActor
  public static func set(_ image: UIImage, playlistId: String, account: AccountInfo) {
    let side = min(image.size.width, image.size.height)
    let crop = CGRect(x: (image.size.width - side) / 2, y: (image.size.height - side) / 2, width: side, height: side)
    let target = CGSize(width: 900, height: 900)
    let renderer = UIGraphicsImageRenderer(size: target)
    let square = renderer.image { _ in
      let scale = target.width / side
      image.draw(in: CGRect(x: -crop.minX * scale, y: -crop.minY * scale,
                            width: image.size.width * scale, height: image.size.height * scale))
    }
    guard let data = square.jpegData(compressionQuality: 0.85) else { return }
    try? data.write(to: file(playlistId, account), options: .atomic)
    let k = key(playlistId, account)
    missing.removeObject(forKey: k as NSString)
    cache.setObject(square, forKey: k as NSString)
    NotificationCenter.default.post(name: changedNotification, object: nil)
  }

  @MainActor
  public static func remove(playlistId: String, account: AccountInfo) {
    try? FileManager.default.removeItem(at: file(playlistId, account))
    let k = key(playlistId, account)
    cache.removeObject(forKey: k as NSString)
    missing.setObject(1, forKey: k as NSString)
    NotificationCenter.default.post(name: changedNotification, object: nil)
  }
}
