import FamilyControls
import ManagedSettings
import SwiftUI
import UIKit

/// Presents the system app picker modally and dismisses exactly the controller it presented.
/// Main thread only.
final class FamilyActivityPickerPresenter {
  typealias Completion = (Result<[BlockedItemRecord]?, Error>) -> Void

  private weak var presented: UIViewController?

  func present(initial items: [BlockedItemRecord], completion: @escaping Completion) {
    guard presented == nil else { return completion(.failure(AppBlockerError.pickerBusy)) }
    guard let presenter = Self.topViewController() else { return completion(.failure(AppBlockerError.noPresenter)) }

    var finished = false
    let finish: (Result<[BlockedItemRecord]?, Error>) -> Void = { result in
      guard !finished else { return }
      finished = true
      completion(result)
    }

    let model = PickerModel(selection: Self.selection(from: items))
    let host = UIHostingController(rootView: PickerScreen(
      model: model,
      onCancel: { [weak self] in self?.dismiss { finish(.success(nil)) } },
      onDone: { [weak self] in
        let records = Self.records(from: model.selection)
        self?.dismiss { finish(.success(records)) }
      }
    ))
    host.presentationController?.delegate = model
    model.onSwipeDismiss = { finish(.success(nil)) }
    presented = host
    presenter.present(host, animated: true)
  }

  private func dismiss(then done: @escaping () -> Void) {
    guard let presented else { return done() }
    presented.dismiss(animated: true, completion: done)
  }

  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
    var top = window?.rootViewController
    while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
    return top
  }

  private static func selection(from items: [BlockedItemRecord]) -> FamilyActivitySelection {
    let tokens = AppBlockerStore.decode(items)
    var selection = FamilyActivitySelection()
    selection.applicationTokens = tokens.apps
    selection.categoryTokens = tokens.categories
    selection.webDomainTokens = tokens.webDomains
    return selection
  }

  private static func records(from selection: FamilyActivitySelection) -> [BlockedItemRecord] {
    selection.applicationTokens.compactMap { AppBlockerStore.encode($0).map { BlockedItemRecord(type: .app, token: $0) } }
      + selection.categoryTokens.compactMap { AppBlockerStore.encode($0).map { BlockedItemRecord(type: .category, token: $0) } }
      + selection.webDomainTokens.compactMap { AppBlockerStore.encode($0).map { BlockedItemRecord(type: .webDomain, token: $0) } }
  }
}

private final class PickerModel: NSObject, ObservableObject, UIAdaptivePresentationControllerDelegate {
  @Published var selection: FamilyActivitySelection
  var onSwipeDismiss: (() -> Void)?

  init(selection: FamilyActivitySelection) {
    self.selection = selection
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    onSwipeDismiss?()
  }
}

private struct PickerScreen: View {
  @ObservedObject var model: PickerModel
  let onCancel: () -> Void
  let onDone: () -> Void

  var body: some View {
    NavigationStack {
      FamilyActivityPicker(selection: $model.selection)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
          ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone) }
        }
    }
  }
}
