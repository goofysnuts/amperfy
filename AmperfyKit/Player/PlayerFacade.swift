//
//  PlayerFacade.swift
//  AmperfyKit
//
//  Created by Maximilian Bauer on 23.11.21.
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

import Foundation
import MediaPlayer

// MARK: - StreamingMaxBitrates

@MainActor
public struct StreamingMaxBitrates {
  public var wifi: StreamingMaxBitratePreference = .noLimit
  public var cellular: StreamingMaxBitratePreference = .noLimit

  public init(wifi: StreamingMaxBitratePreference, cellular: StreamingMaxBitratePreference) {
    self.wifi = wifi
    self.cellular = cellular
  }

  public init() {
    self.wifi = .noLimit
    self.cellular = .noLimit
  }

  public func getActive(networkMonitor: NetworkMonitorFacade) -> StreamingMaxBitratePreference {
    if networkMonitor.isWifiOrEthernet {
      return wifi
    } else {
      return cellular
    }
  }
}

// MARK: - StreamingTranscodings

@MainActor
public struct StreamingTranscodings {
  public var wifi: StreamingFormatPreference = .serverConfig
  public var cellular: StreamingFormatPreference = .serverConfig

  public init(wifi: StreamingFormatPreference, cellular: StreamingFormatPreference) {
    self.wifi = wifi
    self.cellular = cellular
  }

  public init() {
    self.wifi = .serverConfig
    self.cellular = .serverConfig
  }

  public func getActive(networkMonitor: NetworkMonitorFacade) -> StreamingFormatPreference {
    if networkMonitor.isWifiOrEthernet {
      return wifi
    } else {
      return cellular
    }
  }

  public func isTranscodingActive(networkMonitor: NetworkMonitorFacade) -> Bool {
    if networkMonitor.isCellular {
      if cellular != .raw {
        return true
      }
    } else {
      if wifi != .raw {
        return true
      }
    }
    return false
  }
}

// MARK: - Blackbox: Fernsteuerung anderer Geräte

/// While another device (Blackbox on the FireTV) is selected in the player, every playback
/// command of the app is sent to that device instead of the local player.
@MainActor
public protocol PlayerRemoteRedirect: AnyObject {
  var isRemoteActive: Bool { get }
  func remotePlay(playables: [AbstractPlayable], index: Int, shuffle: Bool)
  func remoteEnqueue(playables: [AbstractPlayable], next: Bool)
  /// toggle | play | pause | next | previous | seek | shuffle | repeat
  func remoteCommand(_ action: String, value: Double?)
}

@MainActor
public enum PlayerRemote {
  public static weak var redirect: PlayerRemoteRedirect?

  static var active: PlayerRemoteRedirect? {
    guard let r = redirect, r.isRemoteActive else { return nil }
    return r
  }
}

// MARK: - PlayContext

public struct PlayContext {
  let index: Int
  let name: String
  public let playables: [AbstractPlayable]
  let type: PlayerMode
  public var isKeepIndexDuringShuffle: Bool = false

  public init() {
    self.name = ""
    self.index = 0
    self.playables = []
    self.type = .music
  }

  public init(containable: PlayableContainable) {
    self.name = containable.name
    self.index = 0
    self.playables = containable.playables
    self.type = containable.playContextType
    containable.playedViaContext()
  }

  public init(name: String, index: Int = 0, playables: [AbstractPlayable]) {
    self.name = name
    self.index = index
    self.playables = playables
    self.type = .music
  }

  public init(name: String, type: PlayerMode, index: Int = 0, playables: [AbstractPlayable]) {
    self.name = name
    self.index = index
    self.playables = playables
    self.type = type
  }

  public init(containable: PlayableContainable, index: Int = 0, playables: [AbstractPlayable]) {
    self.name = containable.name
    self.index = index
    self.playables = playables
    self.type = containable.playContextType
    containable.playedViaContext()
  }

  func getActivePlayable() -> AbstractPlayable? {
    guard !playables.isEmpty, index < playables.count else { return nil }
    return playables[index]
  }

  /// Duffel Bag: alle Titel gemischt, Start bei Index 0 – so landet kein Titel „vor“ dem Start und
  /// wird nie gespielt (bei getippten Titeln bleibt dieser vorne)
  func getFullyShuffled() -> PlayContext {
    guard playables.count > 1 else { return self }
    var list = playables
    var first: AbstractPlayable?
    if isKeepIndexDuringShuffle, index < list.count { first = list.remove(at: index) }
    list.shuffle()
    if let first { list.insert(first, at: 0) }
    return PlayContext(name: name, type: type, index: 0, playables: list)
  }

  public func getWithShuffledIndex() -> PlayContext {
    guard !isKeepIndexDuringShuffle else { return self }
    return PlayContext(
      name: name,
      index: (playables.count < 2) ? 0 : Int.random(in: 0 ... playables.count - 1),
      playables: playables
    )
  }

  /// Returns the slice of a `count`-item list to queue when the item at `index` is
  /// tapped, together with that item's index inside the slice. For `count <= maxCount`
  /// the whole list is used; otherwise a `maxCount`-wide window centred on `index` and
  /// clamped to the list bounds, so the tapped item is always contained.
  public static func window(
    count: Int,
    index: Int,
    maxCount: Int
  )
    -> (range: Range<Int>, index: Int) {
    guard count > maxCount else { return (0 ..< count, index) }
    let start = min(max(0, index - maxCount / 2), count - maxCount)
    return (start ..< start + maxCount, index - start)
  }
}

// MARK: - PlayerFacade

@MainActor
public protocol PlayerFacade {
  var prevQueueCount: Int { get }
  func getPrevQueueItems(from: Int, to: Int?) -> [AbstractPlayable]
  func getAllPrevQueueItems() -> [AbstractPlayable]
  var userQueueCount: Int { get }
  func getUserQueueItems(from: Int, to: Int?) -> [AbstractPlayable]
  func getAllUserQueueItems() -> [AbstractPlayable]
  var nextQueueCount: Int { get }
  func getNextQueueItems(from: Int, to: Int?) -> [AbstractPlayable]
  func getAllNextQueueItems() -> [AbstractPlayable]

  var totalPlayDuration: Int { get }
  var remainingPlayDuration: Int { get }
  var volume: Float { get set }
  var isPlaying: Bool { get }
  func getPlayable(at playerIndex: PlayerIndex) -> AbstractPlayable?
  var currentlyPlaying: AbstractPlayable? { get }
  var currentMusicItem: AbstractPlayable? { get }
  var currentPodcastItem: AbstractPlayable? { get }
  var currentRadioNowPlaying: RadioNowPlayingInfo? { get }
  var contextName: String { get }
  var elapsedTime: Double { get }
  var duration: Double { get }
  var isShuffle: Bool { get }
  func toggleShuffle()
  var playbackRate: PlaybackRate { get }
  func setPlaybackRate(_: PlaybackRate)
  var repeatMode: RepeatMode { get }
  func setRepeatMode(_: RepeatMode)
  var isOfflineMode: Bool { get set }
  var isShouldPauseAfterFinishedPlaying: Bool { get set }
  var isAutoCachePlayedItems: Bool { get set }
  var isPopupBarAllowedToHide: Bool { get }
  var musicItemCount: Int { get }
  var podcastItemCount: Int { get }
  var playerMode: PlayerMode { get }
  var playType: PlayType? { get }
  var activeStreamingBitrate: StreamingMaxBitratePreference? { get }
  var activeTranscodingFormat: StreamingFormatPreference? { get }
  func setPlayerMode(_ newValue: PlayerMode)
  var streamingMaxBitrates: StreamingMaxBitrates { get }
  func setStreamingMaxBitrates(to: StreamingMaxBitrates)
  var streamingTranscodings: StreamingTranscodings { get }
  func setStreamingTranscodings(to: StreamingTranscodings)

  func logout(account: Account)

  func insertContextQueue(playables: [AbstractPlayable])
  func appendContextQueue(playables: [AbstractPlayable])
  func insertUserQueue(playables: [AbstractPlayable])
  func appendUserQueue(playables: [AbstractPlayable])
  func insertPodcastQueue(playables: [AbstractPlayable])
  func appendPodcastQueue(playables: [AbstractPlayable])
  func removePlayable(at: PlayerIndex)
  func movePlayable(from: PlayerIndex, to: PlayerIndex)
  func clearUserQueue()
  func clearContextQueue()
  func clearQueues()

  func play()
  func play(context: PlayContext)
  func playShuffled(context: PlayContext)
  func play(playerIndex: PlayerIndex)
  func pause()
  func togglePlayPause()
  func stop()
  func playPrevious()
  func playPreviousOrReplay()
  func playNext()
  func skipForward(interval: Double)
  func skipBackward(interval: Double)
  func seek(toSecond: Double)

  var audioAnalyzer: AudioAnalyzer { get }

  func addNotifier(notifier: MusicPlayable)

  func updateEqualizerEnabled(isEnabled: Bool)
  func updateEqualizerSetting(eqSetting: EqualizerSetting)
  func updateReplayGainEnabled(isEnabled: Bool)
}

extension PlayerFacade {
  public var maxSongsToAddOnce: Int { 500 }
  public var skipForwardPodcastInterval: Double { 30.0 }
  public var skipBackwardPodcastInterval: Double { 15.0 }
  public var skipForwardMusicInterval: Double { 10.0 }
  public var skipBackwardMusicInterval: Double { 10.0 }

  public var skipForwardInterval: Double {
    switch playerMode {
    case .music:
      return skipForwardMusicInterval
    case .podcast:
      return skipForwardPodcastInterval
    }
  }

  public var skipForwardIcon: UIImage {
    switch playerMode {
    case .music:
      return .skipForward10
    case .podcast:
      return .skipForward30
    }
  }

  public var skipBackwardInterval: Double {
    switch playerMode {
    case .music:
      return skipBackwardMusicInterval
    case .podcast:
      return skipBackwardPodcastInterval
    }
  }

  public var skipBackwardIcon: UIImage {
    switch playerMode {
    case .music:
      return .skipBackward10
    case .podcast:
      return .skipBackward15
    }
  }

  public var isSkipAvailable: Bool {
    if let currentlyPlaying = currentlyPlaying,
       currentlyPlaying.isRadio {
      return false
    } else {
      return true
    }
  }

  public var isStopInsteadOfPause: Bool {
    if let currentlyPlaying = currentlyPlaying,
       currentlyPlaying.isRadio {
      return true
    } else {
      return false
    }
  }
}

// MARK: - PlayerFacadeImpl

@MainActor
class PlayerFacadeImpl: PlayerFacade {
  private var playerStatus: PlayerStatusPersistent
  private var queueHandler: PlayQueueHandler
  private let backendAudioPlayer: BackendAudioPlayer
  private let musicPlayer: AudioPlayer
  private let userStatistics: UserStatistics

  init(
    playerStatus: PlayerStatusPersistent,
    queueHandler: PlayQueueHandler,
    musicPlayer: AudioPlayer,
    library: LibraryStorage,
    backendAudioPlayer: BackendAudioPlayer,
    userStatistics: UserStatistics
  ) {
    self.playerStatus = playerStatus
    self.queueHandler = queueHandler
    self.backendAudioPlayer = backendAudioPlayer
    self.musicPlayer = musicPlayer
    self.userStatistics = userStatistics
  }

  var prevQueueCount: Int {
    queueHandler.prevQueueCount
  }

  func getPrevQueueItems(from: Int, to: Int?) -> [AbstractPlayable] {
    queueHandler.getPrevQueueItems(from: from, to: to)
  }

  func getAllPrevQueueItems() -> [AbstractPlayable] {
    queueHandler.getAllPrevQueueItems()
  }

  var userQueueCount: Int {
    queueHandler.userQueueCount
  }

  func getUserQueueItems(from: Int, to: Int?) -> [AbstractPlayable] {
    queueHandler.getUserQueueItems(from: from, to: to)
  }

  func getAllUserQueueItems() -> [AbstractPlayable] {
    queueHandler.getAllUserQueueItems()
  }

  var nextQueueCount: Int {
    queueHandler.nextQueueCount
  }

  func getNextQueueItems(from: Int, to: Int?) -> [AbstractPlayable] {
    queueHandler.getNextQueueItems(from: from, to: to)
  }

  func getAllNextQueueItems() -> [AbstractPlayable] {
    queueHandler.getAllNextQueueItems()
  }

  var totalPlayDuration: Int {
    queueHandler.totalPlayDuration
  }

  var remainingPlayDuration: Int {
    queueHandler.remainingPlayDuration
  }

  var volume: Float {
    get {
      backendAudioPlayer.volume
    }
    set {
      backendAudioPlayer.volume = newValue
    }
  }

  var isPlaying: Bool {
    backendAudioPlayer.isPlaying
  }

  var playType: PlayType? {
    backendAudioPlayer.playType
  }

  var activeStreamingBitrate: StreamingMaxBitratePreference? {
    backendAudioPlayer.activeStreamingBitrate
  }

  var activeTranscodingFormat: StreamingFormatPreference? {
    backendAudioPlayer.activeTranscodingFormat
  }

  func getPlayable(at playerIndex: PlayerIndex) -> AbstractPlayable? {
    queueHandler.getPlayable(at: playerIndex)
  }

  var currentlyPlaying: AbstractPlayable? {
    musicPlayer.currentlyPlaying
  }

  var currentMusicItem: AbstractPlayable? {
    musicPlayer.currentMusicItem
  }

  var currentPodcastItem: AbstractPlayable? {
    musicPlayer.currentPodcastItem
  }

  var currentRadioNowPlaying: RadioNowPlayingInfo? {
    musicPlayer.currentRadioNowPlaying
  }

  var contextName: String {
    guard queueHandler.contextName.isEmpty else { return queueHandler.contextName }
    if queueHandler.prevQueueCount == 0, queueHandler.nextQueueCount == 0,
       queueHandler.currentlyPlaying == nil || queueHandler.isUserQueuePlaying {
      return ""
    } else {
      return "Mixed Context"
    }
  }

  var elapsedTime: Double {
    backendAudioPlayer.elapsedTime
  }

  var duration: Double {
    backendAudioPlayer.duration
  }

  var isShuffle: Bool {
    playerStatus.isShuffle
  }

  func toggleShuffle() {
    if let remote = PlayerRemote.active { remote.remoteCommand("shuffle", value: nil); return }
    playerStatus.setShuffle(!isShuffle)
    musicPlayer.notifyShuffleUpdated()
    musicPlayer.notifyPlaylistUpdated()
  }

  var playbackRate: PlaybackRate {
    playerStatus.playbackRate
  }

  func setPlaybackRate(_ newValue: PlaybackRate) {
    playerStatus.setPlaybackRate(newValue)
    backendAudioPlayer.setPlaybackRate(newValue)
    musicPlayer.notifyPlaybackRateUpdated()
  }

  var repeatMode: RepeatMode {
    playerStatus.repeatMode
  }

  func setRepeatMode(_ newValue: RepeatMode) {
    if let remote = PlayerRemote.active { remote.remoteCommand("repeat", value: nil); return }
    playerStatus.setRepeatMode(newValue)
    musicPlayer.notifyRepeatUpdated()
  }

  var isOfflineMode: Bool {
    get { backendAudioPlayer.isOfflineMode }
    set { backendAudioPlayer.isOfflineMode = newValue }
  }

  var isShouldPauseAfterFinishedPlaying: Bool {
    get { musicPlayer.isShouldPauseAfterFinishedPlaying }
    set { musicPlayer.isShouldPauseAfterFinishedPlaying = newValue }
  }

  var isAutoCachePlayedItems: Bool {
    get { playerStatus.isAutoCachePlayedItems }
    set {
      playerStatus.setAutoCachePlayedItems(newValue)
      backendAudioPlayer.isAutoCachePlayedItems = newValue
    }
  }

  var isPopupBarAllowedToHide: Bool {
    playerStatus.isPopupBarAllowedToHide
  }

  var musicItemCount: Int {
    playerStatus.musicItemCount
  }

  var podcastItemCount: Int {
    playerStatus.podcastItemCount
  }

  var playerMode: PlayerMode {
    playerStatus.playerMode
  }

  func setPlayerMode(_ newValue: PlayerMode) {
    musicPlayer.stopButRemainIndex()
    playerStatus.setPlayerMode(newValue)
    musicPlayer.notifyPlaylistUpdated()
  }

  var streamingMaxBitrates: StreamingMaxBitrates { backendAudioPlayer.streamingMaxBitrates }
  public func setStreamingMaxBitrates(to: StreamingMaxBitrates) {
    backendAudioPlayer.setStreamingMaxBitrates(to: to)
  }

  var streamingTranscodings: StreamingTranscodings { backendAudioPlayer.streamingTranscodings }
  public func setStreamingTranscodings(to: StreamingTranscodings) {
    backendAudioPlayer.setStreamingTranscodings(to: to)
  }

  public func updateEqualizerEnabled(isEnabled: Bool) {
    backendAudioPlayer.updateEqualizerEnabled(isEnabled: isEnabled)
  }

  public func updateEqualizerSetting(eqSetting: EqualizerSetting) {
    backendAudioPlayer.updateEqualizerSetting(eqSetting: eqSetting)
  }

  public func updateReplayGainEnabled(isEnabled: Bool) {
    backendAudioPlayer.updateReplayGainEnabled(isEnabled: isEnabled)
  }

  func logout(account: Account) {
    if queueHandler.logout(account: account) {
      stop()
    }
  }

  func seek(toSecond: Double) {
    if let remote = PlayerRemote.active { remote.remoteCommand("seek", value: toSecond); return }
    userStatistics.usedAction(.playerSeek)
    guard let currentlyPlaying = currentlyPlaying else { return }
    switch currentlyPlaying.derivedType {
    case .podcastEpisode, .song:
      backendAudioPlayer.seek(toSecond: toSecond)
    case .radio:
      break // do nothing
    }
  }

  // Duffel Bag: „Als Nächstes“/„Warteschlange“ landen in der eigenen Liste vor dem restlichen Album/der Playlist
  // („Als Nächstes“ ganz oben, „Warteschlange“ ans Ende dieser Liste). Autoplay/Radio nutzen weiter queueHandler direkt.
  func insertContextQueue(playables: [AbstractPlayable]) {
    insertUserQueue(playables: playables)
  }

  func appendContextQueue(playables: [AbstractPlayable]) {
    appendUserQueue(playables: playables)
  }

  func insertUserQueue(playables: [AbstractPlayable]) {
    if let remote = PlayerRemote.active { remote.remoteEnqueue(playables: playables, next: true); return }
    queueHandler.insertUserQueue(playables: playables)
    musicPlayer.notifyPlaylistUpdated()
  }

  func appendUserQueue(playables: [AbstractPlayable]) {
    if let remote = PlayerRemote.active { remote.remoteEnqueue(playables: playables, next: false); return }
    queueHandler.appendUserQueue(playables: playables)
    musicPlayer.notifyPlaylistUpdated()
  }

  func insertPodcastQueue(playables: [AbstractPlayable]) {
    queueHandler.insertPodcastQueue(playables: playables)
    musicPlayer.notifyPlaylistUpdated()
  }

  func appendPodcastQueue(playables: [AbstractPlayable]) {
    queueHandler.appendPodcastQueue(playables: playables)
    musicPlayer.notifyPlaylistUpdated()
  }

  func removePlayable(at: PlayerIndex) {
    queueHandler.removePlayable(at: at)
  }

  func movePlayable(from: PlayerIndex, to: PlayerIndex) {
    queueHandler.movePlayable(from: from, to: to)
  }

  func clearUserQueue() {
    queueHandler.clearUserQueue()
  }

  func clearContextQueue() {
    if !queueHandler.isUserQueuePlaying {
      if queueHandler.userQueueCount == 0 {
        musicPlayer.stop()
      } else {
        play(playerIndex: PlayerIndex(queueType: .user, index: 0))
      }
    }
    queueHandler.clearContextQueue()
  }

  func clearQueues() {
    musicPlayer.stop()
    queueHandler.clearActiveQueue()
    switch playerStatus.playerMode {
    case .music:
      queueHandler.clearUserQueue()
    case .podcast:
      break
    }
    musicPlayer.notifyPlayerStopped()
  }

  func play() {
    if let remote = PlayerRemote.active { remote.remoteCommand("play", value: nil); return }
    musicPlayer.play()
  }

  func play(context: PlayContext) {
    if let remote = PlayerRemote.active {
      remote.remotePlay(playables: context.playables, index: context.index, shuffle: false)
      return
    }
    setPlayerModeForContextPlay(context.type)
    if playerMode == .music, playerStatus.isShuffle {
      playerStatus.setShuffle(false)
      musicPlayer.notifyShuffleUpdated()
    }
    musicPlayer.play(context: context)
    musicPlayer.notifyPlaylistUpdated()
  }

  private func setPlayerModeForContextPlay(_ newValue: PlayerMode) {
    musicPlayer.pause()
    playerStatus.setPlayerMode(newValue)
  }

  func playShuffled(context: PlayContext) {
    if let remote = PlayerRemote.active {
      guard !context.playables.isEmpty else { return }
      // bereits gemischt ab Index 0 senden: Zufallsmodus des Geräts mit zufälligem Start spielt sonst nur einen Teil
      remote.remotePlay(playables: context.getFullyShuffled().playables, index: 0, shuffle: false)
      return
    }
    setPlayerModeForContextPlay(context.type)
    guard !context.playables.isEmpty else { return }
    if playerStatus.isShuffle { playerStatus.setShuffle(false) }
    let shuffleContext = context.getFullyShuffled()
    musicPlayer.play(context: shuffleContext)
    playerStatus.setShuffle(true)
    musicPlayer.notifyShuffleUpdated()
    musicPlayer.notifyPlaylistUpdated()
  }

  func play(playerIndex: PlayerIndex) {
    musicPlayer.play(playerIndex: playerIndex)
  }

  func pause() {
    if let remote = PlayerRemote.active { remote.remoteCommand("pause", value: nil); return }
    musicPlayer.pause()
  }

  func togglePlayPause() {
    if let remote = PlayerRemote.active { remote.remoteCommand("toggle", value: nil); return }
    musicPlayer.togglePlayPause()
  }

  func stop() {
    musicPlayer.stop()
  }

  func playPrevious() {
    if let remote = PlayerRemote.active { remote.remoteCommand("previous", value: nil); return }
    musicPlayer.playPrevious()
  }

  func playPreviousOrReplay() {
    if let remote = PlayerRemote.active { remote.remoteCommand("previous", value: nil); return }
    musicPlayer.playPreviousOrReplay()
  }

  func playNext() {
    if let remote = PlayerRemote.active { remote.remoteCommand("next", value: nil); return }
    musicPlayer.playNext()
  }

  func skipForward(interval: Double) {
    seek(toSecond: elapsedTime + interval)
  }

  func skipBackward(interval: Double) {
    seek(toSecond: elapsedTime - interval)
  }

  var audioAnalyzer: AudioAnalyzer {
    musicPlayer.audioAnalyzer
  }

  func addNotifier(notifier: MusicPlayable) {
    musicPlayer.addNotifier(notifier: notifier)
  }
}
