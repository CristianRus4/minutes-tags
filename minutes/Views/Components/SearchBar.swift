//
//  SearchBar.swift
//  minutes
//
//  Created by Brian Schachter on 2/21/25.
//

import SwiftUI
import PostHog

// wrapper for UISearchBar to replicate native behavior
struct SearchBar: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    var placeholder: String
    var onSearchTextChanged: () -> Void // trigger search on text change
    var onSearchBarSearchButtonClicked: () -> Void // trigger search on text change

    func makeUIView(context: Context) -> UISearchBar {
        let searchBar = UISearchBar(frame: .zero)
        searchBar.delegate = context.coordinator
        searchBar.placeholder = placeholder
        searchBar.searchBarStyle = .minimal
        searchBar.showsCancelButton = false // hide cancel always — we use our own cancel button so that it can be displayed and enabled whenever there is text in the search bar
        searchBar.enablesReturnKeyAutomatically = true
        searchBar.returnKeyType = .search
        
        //searchBar.searchTextField.backgroundColor = .white // this doesn't work (as of iOS 18) with .minimal style
        // this is a hack to get the background to be white
        searchBar.searchTextField.borderStyle = .none
        searchBar.searchTextField.layer.cornerRadius = 10
        searchBar.searchTextField.backgroundColor = UIColor.systemGray5
        searchBar.searchTextField.keyboardAppearance = .default
        
        return searchBar
    }

    func updateUIView(_ uiView: UISearchBar, context: Context) {
        uiView.text = text
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, UISearchBarDelegate {
        let parent: SearchBar

        init(_ parent: SearchBar) {
            self.parent = parent
        }
        
        func searchBarTextDidBeginEditing(_ searchBar: UISearchBar) {
            withAnimation {
                self.parent.isFocused = true
            }
            
            PostHogSDK.shared.capture("search_bar_tapped")
        }
        
        func searchBarTextDidEndEditing(_ searchBar: UISearchBar) {
            withAnimation {
                parent.isFocused = false
            }
        }

        func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
            // trim leading whitespace
            let trimmedSearchTextSubstring = searchText.drop { $0.isWhitespace }
            let trimmedSearchText = String(trimmedSearchTextSubstring)
            if trimmedSearchTextSubstring.count != searchText.count {
                // we had to trim some leading whitespace
                searchBar.text = String(trimmedSearchText)
                
                // move cursor to end... because otherwise it will end up at the beginning
                DispatchQueue.main.async {
                    if let textField = searchBar.value(forKey: "searchField") as? UITextField {
                        let endPosition = textField.endOfDocument
                        textField.selectedTextRange = textField.textRange(from: endPosition, to: endPosition)
                    }
                }
            }
            
            parent.isFocused = true // set focus to true to avoid glitch when clear button (x button) is tapped IF keyboard is not already shown
            parent.text = trimmedSearchText
            parent.onSearchTextChanged() // trigger search (or autocomplete) as user types
        }

        func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
            parent.onSearchBarSearchButtonClicked() // trigger search
            searchBar.resignFirstResponder() // hide keyboard on search button click
            withAnimation {
                parent.isFocused = false
            }
        }
        
        func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
            searchBar.resignFirstResponder() // hide keyboard on cancel button click
            withAnimation {
                parent.text = ""
                parent.onSearchTextChanged()
                parent.isFocused = false
            }
        }
    }
}
