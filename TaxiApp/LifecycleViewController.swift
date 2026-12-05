//
//  LifecycleViewController.swift
//  TaxiApp
//
//  Created by Sandeep Vijayarao on 12/5/26.
//

import Foundation
import UIKit
import SwiftUI

class LifecycleViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        print("1 viewDidLoad")
        view.backgroundColor = .systemYellow
        let label = UILabel()
        label.text = "Hello from UIKit"
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated); print("2 viewWillAppear")
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated); print("3 viewDidAppear")
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated); print("4 viewWillDisappear")
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated); print("5 viewDidDisappear")
    }
    deinit { print("6 deinit") }
}

// Bridge so SwiftUI can show it
struct LifecycleScreen: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> LifecycleViewController {
        LifecycleViewController()
    }
    func updateUIViewController(_ vc: LifecycleViewController, context: Context) {}
}
