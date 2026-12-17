#if !targetEnvironment(macCatalyst)
    import CarPlay
    import Observation

    // iOS connects this scene only when the profile authorizes CarPlay audio.
    @MainActor final class CarLibrary: NSObject, CPTemplateApplicationSceneDelegate {
        private weak var controller: CPInterfaceController?
        private var list: CPListTemplate?

        func templateApplicationScene(
            _ templateApplicationScene: CPTemplateApplicationScene,
            didConnect interfaceController: CPInterfaceController
        ) {
            controller = interfaceController
            let library = CPListTemplate(title: "Downloaded", sections: [])
            library.emptyViewTitleVariants = ["Download books on your phone to listen here."]
            list = library
            refresh()
            interfaceController.setRootTemplate(library, animated: false, completion: nil)
        }

        func templateApplicationScene(
            _ templateApplicationScene: CPTemplateApplicationScene,
            didDisconnectInterfaceController interfaceController: CPInterfaceController
        ) {
            controller = nil
            list = nil
        }

        private func refresh() {
            guard let list else { return }
            let reader = Reader.shared
            let rows = withObservationTracking {
                reader.orderedEditions.prefix(CPListTemplate.maximumItemCount).compactMap { edition -> CPListItem? in
                    let place = reader.shelf.places[edition.id]
                    guard !edition.damaged, place == nil || place?.revision == edition.revision else { return nil }
                    let row = CPListItem(text: edition.book.title, detailText: edition.book.author)
                    row.isPlaying = reader.shelf.active == edition.id && reader.player.playing
                    row.playbackProgress = CGFloat((place?.position ?? 0) / edition.timeline.duration)
                    row.handler = { [weak self] _, done in
                        reader.player.play(edition.id)
                        if reader.player.playing, reader.shelf.active == edition.id {
                            self?.controller?.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
                        }
                        done()
                    }
                    return row
                }
            } onChange: { [weak self] in
                Task { @MainActor in self?.refresh() }
            }
            list.updateSections(rows.isEmpty ? [] : [CPListSection(items: rows)])
        }
    }
#endif
