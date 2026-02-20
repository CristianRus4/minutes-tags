//
//  UIApplication+Extensions.swift
//  minutes
//
//  Created by Brian Schachter on 4/14/25.
//

import UIKit

extension UIApplication {

    class func getTopViewController(base: UIViewController? = UIApplication.keyWindow()?.rootViewController) -> UIViewController? {

        if let nav = base as? UINavigationController {
            return getTopViewController(base: nav.visibleViewController)

        } else if let tab = base as? UITabBarController, let selected = tab.selectedViewController {
            return getTopViewController(base: selected)

        } else if let presented = base?.presentedViewController {
            return getTopViewController(base: presented)
        }
        return base
    }
    
    class func keyWindow() -> UIWindow? {
        return UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.last
    }
    
    var firstKeyWindow: UIWindow? {
      UIApplication.shared
        .connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .filter { $0.activationState == .foregroundActive }
        .first?.keyWindow
    }
}

