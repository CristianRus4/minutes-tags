//
//  AuthService.swift
//  Moody
//
//  Created by Guilherme Santos on 12/12/22.
//

import AuthenticationServices
import Firebase
import FirebaseAuth
import Foundation
import GoogleSignIn
import RevenueCat
import PostHog

enum LogInProvider: String {
    static let lastUsedLoginProviderKey = "lastUsedLoginProvider"
    
    case google = "google.com"
    case apple = "apple.com"
}

enum LoginState {
    case signedIn
    case signedOut
}

class AuthStore: NSObject, ObservableObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    
    static let shared = AuthStore()
    
    private var storageManager = StorageManager.shared
    private var purchasesManager = PurchasesManager.shared
    
    @Published var loginState: LoginState = .signedOut
    @Published var user: UserProfile?
    @Published var isAuthLoaded: Bool = false
    private var isLoginInProgress = false
    private var shouldDeleteAccount = false
    
    private var authListener: AuthStateDidChangeListenerHandle?
    private var onAppleAuthError: ((_ error: Error) -> Void)?
    private var onAppleAuthSuccess: (() -> Void)?
    
    @Published var showLoadingIndicatorWhileSigningIn: Bool = false // used to show loading indicator while signing in to Firebase
    
    func signup(email: String, password: String) async throws {
        do {
            try await Auth.auth().createUser(withEmail: email, password: password)
        } catch {
            throw error
        }
    }

//  func loginWithEmailAndPassword(email: String, password: String) async throws {
//    do {
//      try await Auth.auth().signIn(withEmail: email, password: password)
//    } catch {
//      throw error
//    }
//  }
    func loginWithGoogle() async -> Bool {
        let googleSignIn = GIDSignIn.sharedInstance
        var googleUser: GIDGoogleUser?
        
        do {
            if googleSignIn.hasPreviousSignIn() {
                print("already signed in")
                googleUser = try await googleSignIn.restorePreviousSignIn()
            } else {
                print("signing in google")
                guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return false }
                guard let rootViewController = windowScene.windows.first?.rootViewController else { return false }
                
                let result = try await googleSignIn.signIn(withPresenting: rootViewController)
                googleUser = result.user
            }
            
            guard let idToken = googleUser?.idToken, let accessToken = googleUser?.accessToken else { return false }
            let credential = GoogleAuthProvider.credential(withIDToken: idToken.tokenString,
                                                           accessToken: accessToken.tokenString)
            
            try await authenticateWithFirebase(credential: credential)
            return true
        } catch {
            print("Google login error: \(error)")
            PostHogSDK.shared.capture("sign_in_with_google_error", properties: ["error": error.localizedDescription])
            self.signOutWithGoogle()
            return false
        }
    }

    func logout() {
        try? Auth.auth().signOut()
        self.signOutWithGoogle()
        
        self.loginState = .signedOut
        Purchases.shared.logOut { customerInfo, error in
            if let error = error {
                print ("Log out error: ", error.localizedDescription)
            }
        }
        PostHogSDK.shared.reset()
    }
    
    private func signOutWithGoogle() {
        GIDSignIn.sharedInstance.signOut()
    }
    
    func deleteAccount(completion: ((Error?) -> Void)? = nil) {
        guard let user = Auth.auth().currentUser else {
            completion?(AuthError.notLoggedIn)
            return
        }
        
        // Note: the delete call forces sign out
        user.delete { error in
            completion?(error)
            
            if let error = error {
                completion?(error)
            } else {
                self.signOutWithGoogle()
                
                self.loginState = .signedOut
                Purchases.shared.logOut { customerInfo, error in
                    if let error = error {
                        print ("Log out error: ", error.localizedDescription)
                    }
                }
                PostHogSDK.shared.reset()
                
                completion?(nil)
            }
        }
    }

    //Logs if new user
    private func authenticateWithFirebase(credential: AuthCredential) async throws {
        
        showLoadingIndicatorWhileSigningIn = true
        
        do {
            let authResult = try await Auth.auth().signIn(with: credential)
            let isNewUser = authResult.additionalUserInfo?.isNewUser ?? false
            if isNewUser {
                StorageManager.setFirebaseField(userID: Auth.auth().currentUser?.uid ?? "error", key: "email", value: Auth.auth().currentUser?.email ?? "error") { success in
                    print("Success")
                }
                PostHogSDK.shared.capture("new_user_signed_up")
                print("IS NEW USER")
            } else {
                PostHogSDK.shared.capture("returning_user_signed_in")
                print("IS RETURNING USER")
            }
            
        } catch {
            throw error
        }
    }

    func startAuthStateListener(navManager: NavigationManager) {
        self.authListener = Auth.auth().addStateDidChangeListener { _, user in
            guard let user = user else {
                // no user — means we've been signed out
                self.user = nil
                self.loginState = .signedOut
                self.isAuthLoaded = true
                navManager.returnToRoot()
                
                
                self.storageManager.resetDataAfterSignOut()
                self.purchasesManager.resetDataAfterSignOut()
                
                return
            }
            
            // we have a user — means we're signed in
            
            let userProfile = UserProfile(email: user.email ?? "",
                                          name: user.displayName ?? "",
                                          photoUrl: user.photoURL,
                                          firebaseUser: user)
            self.user = userProfile
            self.loginState = .signedIn
            self.isAuthLoaded = true
            
            DispatchQueue.global(qos: .background).async {
                self.purchasesManager.checkIfUnlimited { isUnlimited in
                    //
                }
                self.purchasesManager.checkIfUserExceededFreeLimit(userID: user.uid) { userHasExceededFreeLimit in
                    //
                }
            }
            
            navManager.returnToRoot()
        }
  }

    func removeAuthStateListener(navManager: NavigationManager) {
        guard let authListener = self.authListener else { return }
        Auth.auth().removeStateDidChangeListener(authListener)
    }
    
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        return ASPresentationAnchor(frame: .zero)
    }
    
    func stopLoadingIndicator() {
        showLoadingIndicatorWhileSigningIn = false
    }
    
    // MARK: - Apple Authentication
    
    func loginWithApple(shouldDeleteAccount: Bool = false) async -> Bool {
        // Prevent starting a new login if one is already in progress
        guard !isLoginInProgress else {
            print("already loggin in, returning false")
            return false
        }
        
        guard let topVC = UIApplication.getTopViewController() else {
            return false
        }
        
        self.shouldDeleteAccount = shouldDeleteAccount
        
        isLoginInProgress = true // Set the flag to true

        let nonce = AuthCryptoService.randomNonceString()
        let appleIdProvider = ASAuthorizationAppleIDProvider()
        let request = appleIdProvider.createRequest()
        request.requestedScopes = [.email, .fullName]
        request.nonce = AuthCryptoService.sha256(nonce)

        let authorizationController = ASAuthorizationController(authorizationRequests: [request])
        authorizationController.delegate = self
        authorizationController.presentationContextProvider = topVC
        authorizationController.performRequests()

        return await withCheckedContinuation { continuation in
            self.onAppleAuthSuccess = {
                DispatchQueue.main.async {
                    self.isLoginInProgress = false // Reset the flag
                    self.shouldDeleteAccount = false // Reset the flag
                }
                continuation.resume(returning: true)
            }
            self.onAppleAuthError = { error in
                DispatchQueue.main.async {
                    self.isLoginInProgress = false // Reset the flag
                    self.shouldDeleteAccount = false // Reset the flag
                }
                continuation.resume(returning: false)
            }
        }
    }
    
    private func authenticateWithAppleIDCredential(appleIDCredential: ASAuthorizationAppleIDCredential) {
        guard let appleIdToken = appleIDCredential.identityToken else {
            print("Unable to fetch identity token")
            self.onAppleAuthError?(AuthError.noIdentityToken)
            return
        }
        
        guard let idTokenString = String(data: appleIdToken, encoding: .utf8) else {
            print("Unable to serialize token string from data: \(appleIdToken.debugDescription)")
            self.onAppleAuthError?(AuthError.idTokenStringFailed)
            return
        }
        
        let credential = OAuthProvider.credential(providerID: .apple, idToken: idTokenString, rawNonce: AuthCryptoService.currentNonce)
        
        Task {
            do {
                try await self.authenticateWithFirebase(credential: credential)
                self.onAppleAuthSuccess?()
            } catch {
                self.onAppleAuthError?(error)
                
                print("Apple login error (Firebase auth failed): \(error)")
                PostHogSDK.shared.capture("sign_in_with_apple_error_firebase_auth", properties: ["error": error.localizedDescription])
            }
        }
    }
    
    // this function is used to permanently revoke the SIWA when user deletes account — so that we are guaranteed to receive a user email from Apple if the user ever signs up again
    private func revokeSIWATokenWithAppleIDCredential(appleIDCredential: ASAuthorizationAppleIDCredential) {
        guard let appleAuthCode = appleIDCredential.authorizationCode else {
            print("Unable to fetch authorization code")
            self.onAppleAuthError?(AuthError.noAuthorizationCode)
            return
        }
        
        guard let authCodeString = String(data: appleAuthCode, encoding: .utf8) else {
            print("Unable to serialize auth code string from data: \(appleAuthCode.debugDescription)")
            self.onAppleAuthError?(AuthError.authCodeStringFailed)
            return
        }
        
        guard let appleIdToken = appleIDCredential.identityToken else {
            print("Unable to fetch identity token")
            self.onAppleAuthError?(AuthError.noIdentityToken)
            return
        }
        
        guard let idTokenString = String(data: appleIdToken, encoding: .utf8) else {
            print("Unable to serialize token string from data: \(appleIdToken.debugDescription)")
            self.onAppleAuthError?(AuthError.idTokenStringFailed)
            return
        }
        
        let credential = OAuthProvider.credential(providerID: .apple, idToken: idTokenString, rawNonce: AuthCryptoService.currentNonce)
        
        Task {
            do {
                _ = try await Auth.auth().currentUser?.reauthenticate(with: credential) // reauthenticating is needed to delete the Firebase account
                try await Auth.auth().revokeToken(withAuthorizationCode: authCodeString) // revoke SIWA token
                self.onAppleAuthSuccess?()
            } catch {
                self.onAppleAuthError?(AuthError.revokeSIWATokenFailed)
            }
        }
    }
    
    // MARK: - ASAuthorizationControllerDelegate

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        
        guard let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential else {
            self.onAppleAuthError?(AuthError.noCredential)
            return
        }
        
        if shouldDeleteAccount == true {
            revokeSIWATokenWithAppleIDCredential(appleIDCredential: appleIDCredential)
        } else {
            authenticateWithAppleIDCredential(appleIDCredential: appleIDCredential)
        }
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        self.onAppleAuthError?(error)
        
        var errorDescription = error.localizedDescription
        
        if let error = error as? ASAuthorizationError {
            switch error.code {
            case .unknown:
                errorDescription = "Unknown"
            case .canceled:
                errorDescription = "Cancelled"
            case .invalidResponse:
                errorDescription = "Invalid response"
            case .notHandled:
                errorDescription = "Not handled"
            case .failed:
                errorDescription = "Failed"
            case .notInteractive:
                errorDescription = "Not interactive"
            default:
                errorDescription = error.localizedDescription
            }
        }
        
        print("Apple login error (ASAuthorizationController delegate): \(errorDescription)")
        PostHogSDK.shared.capture("sign_in_with_apple_error_asauth_delegate", properties: ["error": errorDescription])
    }
}

// For signing in with Apple
extension UIViewController: @retroactive ASAuthorizationControllerPresentationContextProviding {
    public func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        return self.view.window!
    }
}
