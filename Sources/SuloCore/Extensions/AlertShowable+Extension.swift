import UIKit

public extension AlertShowable where Self: UIViewController {
    func showAlert(
        title: String? = nil,
        message: String,
        confirmButtonTitle: String = "OK",
        confirmAction: VoidAction?
    ) {
        let alertController = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alertController.addAction(createAction(title: confirmButtonTitle, style: .default, handler: confirmAction))
        present(alertController, animated: true)
    }
    
    func showAlert(
        title: String?,
        message: String,
        confirmButtonTitle: String = "OK",
        destructiveButtonTitle: String = "Cancel",
        destructiveButtonAction: VoidAction?,
        confirmAction: VoidAction?
    ) {
        let alertController = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alertController.addAction(createAction(title: confirmButtonTitle, style: .default, handler: confirmAction))
        
        if let destructiveButtonAction {
            alertController.addAction(createAction(title: destructiveButtonTitle, style: .destructive, handler: destructiveButtonAction))
        }
        
        present(alertController, animated: true)
    }
    
    private func createAction(title: String, style: UIAlertAction.Style, handler: VoidAction?) -> UIAlertAction {
        return .init(title: title, style: style, handler: { _ in handler?() })
    }
}
