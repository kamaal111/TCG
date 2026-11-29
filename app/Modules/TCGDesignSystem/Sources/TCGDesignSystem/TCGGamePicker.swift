//
//  TCGGamePicker.swift
//  TCGDesignSystem
//

import SwiftUI
import TCGModels

public struct TCGGamePicker: View {
    private enum Selection {
        case game(Binding<CardGame>)
        case allGames(Binding<CardGame?>)
    }

    private let selection: Selection

    public init(selection: Binding<CardGame>) {
        self.selection = .game(selection)
    }

    public init(allGames selection: Binding<CardGame?>) {
        self.selection = .allGames(selection)
    }

    public var body: some View {
        switch selection {
        case .game(let selection):
            menu(game: selection.wrappedValue, control: .game(selection: selection))
        case .allGames(let selection):
            menu(game: selection.wrappedValue, control: .allGames(selection: selection))
        }
    }

    private func menu(game: CardGame?, control: TCGSortFilterControls.Control) -> some View {
        TCGSortFilterControls(
            summary: [TCGSortFilterControls.gameLabel(game)],
            controls: [control]
        )
    }
}
