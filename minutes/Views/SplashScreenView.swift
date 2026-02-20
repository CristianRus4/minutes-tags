//
//  SplashScreenView.swift
//  slateapp
//
//  Created by Declan Gessel2 on 6/5/24.
//

import SwiftUI

struct SplashScreenView: View {
    @ObservedObject private var authStore = AuthStore.shared
    
    @State var isActive : Bool = false
    
    var body: some View {
        Group {
            if isActive && authStore.isAuthLoaded {
                RootNavigationView()
            }
            else {
                LogoSplashScreen()
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                            self.isActive = true
                            print("isActive = true")
                        }
                    }
            }
        }
    }
}

struct LogoSplashScreen: View {
    var body: some View {
        ZStack {
            Color(.white) // Hex color #101C2A
                .edgesIgnoringSafeArea(.all)
            HStack{
                Image("Logo")
                    .resizable()
                    .frame(width: 20, height: 20)
                
                Text("minutes")
                //                    .font(.title)
                    .fontWeight(.bold)
                    .foregroundColor(.black)
            }
        }
    }
}

#Preview {
    SplashScreenView()
}
