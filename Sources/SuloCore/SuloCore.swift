public protocol XIBLoadable {
    func loadXIB()
}

public typealias VoidAction = () -> ()
public protocol AlertShowable {
    func showAlert(
        title: String?,
        message: String,
        confirmButtonTitle: String,
        confirmAction: VoidAction?
    )
    func showAlert(
        title: String?,
        message: String,
        confirmButtonTitle: String,
        destructiveButtonTitle: String,
        destructiveButtonAction: VoidAction?,
        confirmAction: VoidAction?
    )
}
