//
//  LoginViewViewModel.swift
//  Moody
//
//  Created by Guilherme Santos on 12/12/22.
//

import Foundation

@MainActor
class WelcomeViewModel: ObservableObject {
  @Published var email = ""
  @Published var password = ""
  @Published var isButtonLoading = false
  var isButtonDisabled: Bool {
    return isButtonLoading || email.isEmpty || password.isEmpty
  }

//  func loginWithEmailAndPassword(authStore: AuthStore) async {
//    do {
//      try await authStore.loginWithEmailAndPassword(email: email, password: password)
//    } catch {
//      showAlert(title: "Error", message: error.localizedDescription)
//    }
//  }

    func loginWithGoogle(authStore: AuthStore) async -> Bool {
        let success = await authStore.loginWithGoogle()
        return success
    }

    func loginWithApple(authStore: AuthStore) async -> Bool {
        let success = await authStore.loginWithApple()
        print("success in model", success)
        return success
    }
}
