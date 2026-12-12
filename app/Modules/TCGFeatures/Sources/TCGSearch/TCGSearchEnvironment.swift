//
//  TCGSearchEnvironment.swift
//  TCGFeatures
//

import SwiftUI
import TCGSearchCore

extension View {
    public func tcgSearch(_ search: TCGSearch) -> some View { environment(search) }
}
