import UIKit

open class XIBView: UIView, XIBLoadable {
    
    public override init(frame: CGRect) {
        super.init(frame: frame)
        loadXIB()
    }
    
    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        loadXIB()
    }
    
}
